using Microsoft.Extensions.Configuration;

namespace GestionDocumental.Api.Configuration
{
    /// <summary>
    /// Secretos que deben venir obligatoriamente de variables de entorno.
    ///
    /// ASP.NET Core ya mapea "Jwt:Key" a Jwt__Key y
    /// "ConnectionStrings:DefaultConnection" a ConnectionStrings__DefaultConnection.
    /// No existen valores de respaldo en código ni en appsettings: si faltan,
    /// la API se detiene con un mensaje que indica qué variable definir.
    /// </summary>
    public static class SecretosRequeridos
    {
        public const string CadenaConexionVariable = "ConnectionStrings__DefaultConnection";
        public const string JwtClaveVariable = "Jwt__Key";

        public static string CadenaConexion(IConfiguration configuration)
        {
            return Requerir(
                configuration.GetConnectionString("DefaultConnection"),
                "ConnectionStrings:DefaultConnection",
                CadenaConexionVariable);
        }

        public static string JwtClave(IConfiguration configuration)
        {
            return Requerir(configuration["Jwt:Key"], "Jwt:Key", JwtClaveVariable);
        }

        private static string Requerir(string? valor, string clave, string variable)
        {
            if (!string.IsNullOrWhiteSpace(valor))
            {
                return valor;
            }

            throw new InvalidOperationException(
                $"Falta el secreto obligatorio '{clave}'. Defínelo con la variable de entorno '{variable}'.");
        }
    }
}
