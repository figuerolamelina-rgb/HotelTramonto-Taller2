using System.Data;
using HotelTramonto.Datos;
using HotelTramonto.Negocios;

namespace HotelTramonto.Pruebas;

[TestClass]
public class ServiciosHabitacionTests
{
    private sealed class Datos : IDetalleServicioDatos
    {
        public readonly List<(int servicio, int reserva, int cantidad, decimal precio, int habitacion, Guid operacion)> Solicitudes = [];
        public int? ReservaConCheckIn;
        public List<int> ConsultasEstadia { get; } = [];
        public bool TieneEstadiaAbierta(int idReserva)
        {
            ConsultasEstadia.Add(idReserva);
            return ReservaConCheckIn == idReserva;
        }

        public int? Filtro;
        public DataTable Tabla = new();
        public void Insertar(int servicio, int reserva, int cantidad, decimal precio, int habitacion, Guid operacion)
            => Solicitudes.Add((servicio, reserva, cantidad, precio, habitacion, operacion));
        public DataTable ListarPorReserva(int reserva, int? habitacion = null)
        {
            Filtro = habitacion;
            return Tabla;
        }
    }

    private readonly string carpeta = Path.Combine(Path.GetTempPath(), "tramonto-consumos-" + Guid.NewGuid());

    [TestCleanup]
    public void LimpiarDiario()
    {
        if (Directory.Exists(carpeta)) Directory.Delete(carpeta, recursive: true);
    }

    [TestMethod]
    public void CheckOutMientrasEstaAbiertoElFormulario_RechazaAntesDeCrearElCargo()
    {
        var datos = new Datos { ReservaConCheckIn = 3 };
        var negocio = new DetalleServicioNegocios(datos, "RECEPCIONISTA");
        var diario = new DiarioOperaciones(carpeta);
        var solicitud = new SolicitudConsumo(2, 3, 4, 25.50m, 5);
        Assert.IsTrue(negocio.AdmiteConsumos(3));
        datos.ReservaConCheckIn = 4; // Hay otra estadía abierta, pero la seleccionada ya cerró.
        Assert.ThrowsExactly<EstadiaSinCheckInAbiertoException>(() => negocio.Registrar(diario, solicitud));
        CollectionAssert.AreEqual(new[] { 3, 3 }, datos.ConsultasEstadia);
        Assert.AreEqual(0, datos.Solicitudes.Count);
        Assert.IsNull(diario.Leer<SolicitudConsumo>("consumo:3"));
        Assert.AreSame(datos.Tabla, negocio.ListarPorReserva(3));
    }

    [TestMethod]
    public void RecuperarDespuesDelCheckOut_ConservaElMismoIdYRechazaUnSegundoCargo()
    {
        var datos = new Datos { ReservaConCheckIn = 3 };
        var negocio = new DetalleServicioNegocios(datos, "ADMINISTRADOR");
        var solicitud = new SolicitudConsumo(2, 3, 4, 25.50m, 5);
        var primero = negocio.Registrar(new DiarioOperaciones(carpeta), solicitud);
        // SQL contestó, pero el cliente cerró antes de confirmar el diario.
        datos.ReservaConCheckIn = null;
        var diario = new DiarioOperaciones(carpeta);
        Assert.ThrowsExactly<InvalidOperationException>(() => negocio.Registrar(diario, solicitud with { Cantidad = 10 }));
        var recuperado = negocio.Registrar(diario, solicitud);
        Assert.AreEqual(primero.Id, recuperado.Id);
        Assert.AreEqual(datos.Solicitudes[0], datos.Solicitudes[1]);
        CollectionAssert.AreEqual(new[] { 3 }, datos.ConsultasEstadia);
        diario.Confirmar("consumo:3", recuperado.Id);
        Assert.ThrowsExactly<EstadiaSinCheckInAbiertoException>(() => negocio.Registrar(diario, solicitud));
        Assert.AreEqual(2, datos.Solicitudes.Count);
    }

    [TestMethod]
    public void SinPermisoODatosInvalidos_NoConsultaLaEstadiaNiCreaUnaSolicitud()
    {
        var datos = new Datos();
        var diario = new DiarioOperaciones(carpeta);
        var solicitud = new SolicitudConsumo(2, 3, 1, 25.50m, 5);
        var gerente = new DetalleServicioNegocios(datos, "GERENTE");
        Assert.ThrowsExactly<UnauthorizedAccessException>(() => gerente.AdmiteConsumos(3));
        Assert.ThrowsExactly<UnauthorizedAccessException>(() => gerente.Registrar(diario, solicitud));
        Assert.ThrowsExactly<ArgumentException>(() =>
            new DetalleServicioNegocios(datos, "RECEPCIONISTA").Registrar(diario, solicitud with { Cantidad = 0 }));
        Assert.AreEqual(0, datos.ConsultasEstadia.Count);
        Assert.AreEqual(0, datos.Solicitudes.Count);
        Assert.IsNull(diario.Leer<SolicitudConsumo>("consumo:3"));
    }

    [TestMethod]
    [DataRow(0, 1, 1, 1)]
    [DataRow(1, 0, 1, 1)]
    [DataRow(1, 1, 0, 1)]
    [DataRow(1, 1, 1, 0)]
    [DataRow(1, 1, -1, 1)]
    public void IdentificadoresYCantidadInvalidos_NoLleganADatos(int servicio, int reserva, int cantidad, int habitacion)
    {
        var datos = new Datos();
        Assert.ThrowsExactly<ArgumentException>(() =>
            new DetalleServicioNegocios(datos, "RECEPCIONISTA").Insertar(servicio, reserva, cantidad, 20m, habitacion, Guid.NewGuid()));
        Assert.AreEqual(0, datos.Solicitudes.Count);
    }

    [TestMethod]
    public void ImportesInvalidos_NoLleganADatos()
    {
        foreach (decimal precio in new[] { 0m, -1m, 1.001m, 100000000m })
        {
            var datos = new Datos();
            Assert.ThrowsExactly<ArgumentException>(() =>
                new DetalleServicioNegocios(datos, "RECEPCIONISTA").Insertar(1, 1, 1, precio, 1, Guid.NewGuid()));
            Assert.AreEqual(0, datos.Solicitudes.Count);
        }
        Assert.ThrowsExactly<ArgumentException>(() =>
            new DetalleServicioNegocios(new Datos(), "RECEPCIONISTA").Insertar(1, 1, 2, 99999999.99m, 1, Guid.NewGuid()));
    }

    [TestMethod]
    public void OperacionVacia_SeRechaza()
    {
        Assert.ThrowsExactly<ArgumentException>(() =>
            new DetalleServicioNegocios(new Datos(), "RECEPCIONISTA").Insertar(1, 1, 1, 20m, 1, Guid.Empty));
    }

    [TestMethod]
    public void Reintento_ConservaOperacionYDatosParaValidacionSQL()
    {
        var datos = new Datos();
        var negocio = new DetalleServicioNegocios(datos, "RECEPCIONISTA");
        Guid operacion = Guid.NewGuid();
        negocio.Insertar(2, 3, 4, 25.50m, 5, operacion);
        negocio.Insertar(2, 3, 4, 25.50m, 5, operacion);
        Assert.AreEqual(datos.Solicitudes[0], datos.Solicitudes[1]);
        Assert.AreEqual((2, 3, 4, 25.50m, 5, operacion), datos.Solicitudes[0]);
        // La deduplicación es responsabilidad SQL, no se simula aquí.
    }

    [TestMethod]
    public void ConsultaHistorica_ConservaNullYPrecioSinRecalcular()
    {
        var datos = new Datos();
        datos.Tabla.Columns.Add("id_habitacion", typeof(int));
        datos.Tabla.Columns.Add("precio_unitario", typeof(decimal));
        datos.Tabla.Rows.Add(DBNull.Value, 12.50m);
        var negocio = new DetalleServicioNegocios(datos, "RECEPCIONISTA");
        var tabla = negocio.ListarPorReserva(1);
        Assert.IsNull(datos.Filtro);
        Assert.IsTrue(tabla.Rows[0].IsNull("id_habitacion"));
        Assert.AreEqual(12.50m, tabla.Rows[0]["precio_unitario"]);
        negocio.ListarPorReserva(1, 7);
        Assert.AreEqual(7, datos.Filtro);
        Assert.ThrowsExactly<ArgumentException>(() => negocio.ListarPorReserva(1, 0));
    }
}
