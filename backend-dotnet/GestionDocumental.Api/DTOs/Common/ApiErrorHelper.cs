using System;
using Microsoft.Data.SqlClient;

namespace GestionDocumental.Api.DTOs.Common
{
    /// <summary>
    /// Convierte excepciones en mensajes seguros para el cliente.
    ///
    /// LosThrow/RAISERROR de los procedimientos almacenados usan números 50001-50060
    /// y contienen reglas de negocio que la interfaz debe mostrar (por ejemplo,
    /// "Debe concluir la elaboración del informe..."). El resto de errores SQL y
    /// las excepciones genéricas se sustituyen por un mensaje neutro; el detalle
    /// técnico queda en la salida de errores del servidor, nunca en la respuesta.
    /// </summary>
    public static class ApiErrorHelper
    {
        public const string MensajeGenerico =
            "No se pudo completar la operación. Intente nuevamente o contacte al administrador del sistema.";

        public static string MensajeSeguro(Exception ex)
        {
            if (ex is SqlException sqlEx && sqlEx.Number >= 50000 && sqlEx.Number < 60000)
            {
                return sqlEx.Message;
            }

            Console.Error.WriteLine($"[API ERROR] {ex.GetType().Name}: {ex}");
            return MensajeGenerico;
        }
    }
}
