
using System;
using System.Data;
using HotelTramonto.Datos;

namespace HotelTramonto.Negocios
{
    public class DetalleServicioNegocios
    {
        private readonly string? rol;

        private readonly IDetalleServicioDatos datos;

        public DetalleServicioNegocios(string? rol = null) : this(new DetalleServicioDatos(), rol) { }

        public DetalleServicioNegocios(IDetalleServicioDatos datos, string? rol = null)
        {
            this.rol = rol;
            this.datos = datos ?? throw new ArgumentNullException(nameof(datos));
        }

        public bool AdmiteConsumos(int idReserva)
        {
            PermisosOperacion.Exigir(rol);
            if (idReserva <= 0) throw new ArgumentException("La reserva seleccionada no es válida.");
            return datos.TieneEstadiaAbierta(idReserva);
        }

        public static string ClaveConsumo(int idReserva) => "consumo:" + idReserva;

        public DiarioOperaciones.Resultado<bool> Registrar(DiarioOperaciones diario, SolicitudConsumo solicitud)
        {
            ValidarSolicitud(solicitud);
            return diario.Ejecutar(ClaveConsumo(solicitud.IdReserva), solicitud,
                contexto => Enviar(solicitud, contexto.Id),
                validarNueva: () =>
                {
                    if (!AdmiteConsumos(solicitud.IdReserva))
                        throw new EstadiaSinCheckInAbiertoException();
                });
        }

        // Un identificador ya emitido puede recuperar un consumo confirmado antes del cierre.
        // SQL distingue esa repetición de un cargo nuevo bajo el bloqueo de la reserva.
        public void Insertar(int idServicio, int idReserva, int cantidad, decimal precioUnitario,
            int idHabitacion, Guid idOperacion)
        {
            var solicitud = new SolicitudConsumo(idServicio, idReserva, cantidad, precioUnitario, idHabitacion);
            ValidarSolicitud(solicitud);
            if (idOperacion == Guid.Empty) throw new ArgumentException("La operación no es válida.");
            Enviar(solicitud, idOperacion);
        }

        private void ValidarSolicitud(SolicitudConsumo solicitud)
        {
            PermisosOperacion.Exigir(rol);
            if (solicitud.IdHabitacion <= 0) throw new ArgumentException("Seleccioná una habitación válida.");
            if (solicitud.IdServicio <= 0)
                throw new ArgumentException(
                    "El servicio seleccionado no es válido.");

            if (solicitud.IdReserva <= 0)
                throw new ArgumentException(
                    "La reserva seleccionada no es válida.");

            if (solicitud.Cantidad <= 0)
                throw new ArgumentException(
                    "La cantidad debe ser mayor que cero.");

            if (solicitud.Precio <= 0)
                throw new ArgumentException(
                    "El precio unitario debe ser mayor que cero.");

            if (solicitud.Precio > 99999999.99m || decimal.Round(solicitud.Precio, 2) != solicitud.Precio ||
                (decimal)solicitud.Cantidad * solicitud.Precio > 99999999.99m)
                throw new ArgumentException("El importe supera el límite o contiene decimales inválidos.");
        }

        private bool Enviar(SolicitudConsumo solicitud, Guid idOperacion)
        {
            datos.Insertar(solicitud.IdServicio, solicitud.IdReserva, solicitud.Cantidad, solicitud.Precio,
                solicitud.IdHabitacion, idOperacion);
            return true;
        }

        public DataTable HabitacionesDeReserva(int idReserva)
        {
            PermisosOperacion.Exigir(rol);
            if (idReserva <= 0) throw new ArgumentException("La reserva no es válida.");
            return new DetalleReservaDatos().ListarPorReserva(idReserva);
        }

        public DataTable ListarPorReserva(int idReserva, int? idHabitacion = null)
        {
            PermisosOperacion.Exigir(rol);
            if (idReserva <= 0 || idHabitacion <= 0)
                throw new ArgumentException(
                    "El ID de la reserva no es válido.");

            return datos.ListarPorReserva(idReserva, idHabitacion);
        }
    }

    public sealed class EstadiaSinCheckInAbiertoException : InvalidOperationException
    {
        public const string Motivo = "Los consumos nuevos requieren un check-in abierto. Podés consultar el historial después del check-out.";

        public EstadiaSinCheckInAbiertoException() : base(Motivo) { }
    }
}
