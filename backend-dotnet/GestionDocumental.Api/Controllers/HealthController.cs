using System;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using GestionDocumental.Api.Data;
using GestionDocumental.Api.DTOs.Common;

namespace GestionDocumental.Api.Controllers
{
    [ApiController]
    [Route("api/[controller]")]
    public class HealthController : ControllerBase
    {
        private readonly AppDbContext _context;
        private readonly IWebHostEnvironment _env;

        public HealthController(AppDbContext context, IWebHostEnvironment env)
        {
            _context = context;
            _env = env;
        }

        [HttpGet]
        public async Task<IActionResult> GetHealth()
        {
            bool esDesarrollo = _env.IsDevelopment();

            try
            {
                bool canConnect = await _context.Database.CanConnectAsync();
                var connection = _context.Database.GetDbConnection();
                var uptime = (int)(DateTime.UtcNow - System.Diagnostics.Process.GetCurrentProcess().StartTime.ToUniversalTime()).TotalSeconds;

                var data = new
                {
                    status = canConnect ? "OK" : "ERROR",
                    framework = ".NET 8.0 LTS Web API",
                    environment = esDesarrollo ? (_env.EnvironmentName) : "Producción",
                    uptimeSeconds = uptime,
                    database = new
                    {
                        connected = canConnect,
                        engine = esDesarrollo ? "Microsoft SQL Server 2022 (Docker)" : "Motor de base de datos institucional",
                        server = esDesarrollo ? connection.DataSource : "No divulgado",
                        databaseName = esDesarrollo ? connection.Database : "No divulgado",
                        provider = esDesarrollo ? "Microsoft.EntityFrameworkCore.SqlServer" : "Proveedor institucional",
                        status = canConnect ? "Conectado" : "Desconectado"
                    },
                    serverTime = DateTime.UtcNow
                };

                return Ok(ApiResponse<object>.Ok(data, "Servicio backend operativo"));
            }
            catch (Exception ex)
            {
                var errorData = new
                {
                    status = "ERROR",
                    framework = ".NET 8.0 LTS Web API",
                    database = new
                    {
                        connected = false,
                        engine = esDesarrollo ? "Microsoft SQL Server 2022" : "Motor de base de datos institucional",
                        error = esDesarrollo ? ex.Message : "Error interno de conexión.",
                        status = "Error de conexión"
                    },
                    serverTime = DateTime.UtcNow
                };

                return StatusCode(500, ApiResponse<object>.Fail("Fallo de conexión", errorData));
            }
        }
    }
}
