"""Contratos y consultas de saldos sobre tablas en memoria, sin una conexión a SQL Server."""
import hashlib
import re
import sqlite3
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SQL = ROOT / 'base de datos HotelTramonto'
SCRIPT = (SQL / 'servicios-habitaciones/11_SaldosReservas.sql').read_text(encoding='utf-8')
LITERAL = r"N'(?:''|[^'])*'"
TERM = rf'(?:{LITERAL}|@listar|@columnas)'
EXPR = rf'{TERM}(?:\s*\+\s*{TERM})*'


def modulos():
    # Evaluar únicamente las concatenaciones de literales del manifiesto de DDL.
    variables = {}
    def leer(expr):
        return ''.join(variables[p] if p.startswith('@') else p[2:-1].replace("''", "'")
                       for p in re.findall(TERM, expr))

    for var, expr in re.findall(rf'DECLARE (@columnas|@listar) nvarchar\(\w+\) = ({EXPR});', SCRIPT):
        variables[var] = leer(expr)
    filas = re.findall(rf"\(\d+, N'(\w+)', '[PV]', ({EXPR}), (?:NULL|0x[0-9a-f]+),", SCRIPT)
    return {nombre: leer(expr) for nombre, expr in filas}


class SaldosReservas(unittest.TestCase):
    def setUp(self):
        self.sql = modulos()
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.row_factory = sqlite3.Row
        # Importes enteros en centavos, incluidos consumos históricos sin habitación.
        self.db.executescript("""
            CREATE TABLE Reservas(id_reserva, id_huesped, id_usuario, fecha_entrada, fecha_salida,
                estado, total, observaciones, fecha_creacion, fecha_checkin, fecha_checkout);
            CREATE TABLE Huespedes(id_huesped,nombre,apellido);
            CREATE TABLE Usuarios(id_usuario,nombre,apellido);
            CREATE TABLE Habitaciones(id_habitacion,numero);
            CREATE TABLE DetalleReservas(id_reserva,id_habitacion);
            CREATE TABLE Pagos(id_reserva,tipo_pago,estado,monto);
            CREATE TABLE DetalleServicios(id_reserva,id_habitacion,cantidad,precio_unitario);
            INSERT INTO Reservas VALUES (1,1,NULL,1,3,'CHECKIN',10001,NULL,1,NULL,NULL),
                                        (2,2,NULL,4,7,'CONFIRMADA',4000,NULL,2,NULL,NULL);
            INSERT INTO Habitaciones VALUES (1,'101'),(2,'102');
            INSERT INTO DetalleReservas VALUES (1,1),(1,2);
            INSERT INTO DetalleServicios VALUES (1,1,2,125),(1,NULL,1,301);
            INSERT INTO Pagos VALUES (1,'PAGO_INICIAL','APROBADO',1300),(1,'SALDO_ALOJAMIENTO','APROBADO',99),
                (1,'SERVICIOS_ADICIONALES','APROBADO',51),(1,'SALDO_ALOJAMIENTO','PENDIENTE',8000),
                (1,'PAGO_INICIAL','RECHAZADO',200),(1,'SERVICIOS_ADICIONALES','REEMBOLSADO',300),
                (NULL,'PAGO_INICIAL','APROBADO',5000);
        """)
        view = self.sql['vw_Reserva_GestionConSaldos'].replace('dbo.', '').replace("N'", "'")
        # group_concat permite ejecutar el agregado en SQLite. SQL Express usa
        # la expresión original con el orden de habitaciones.
        view, n = re.subn(r"STRING_AGG\(CONVERT\(nvarchar\(max\), h.numero\), ', '\)\s+"
                          r"WITHIN GROUP \(ORDER BY h.numero, h.id_habitacion\)", "group_concat(h.numero, ', ')", view)
        self.assertEqual(1, n)
        self.db.execute('CREATE VIEW vw_Reserva_GestionConSaldos ' + view)

    def consulta(self, nombre, **params):
        sentencias = re.findall(r'\bSELECT\s+.*?;', self.sql['sp_Reserva_' + nombre].replace('dbo.', ''), re.S)
        if nombre == 'ConsultarSaldo':
            lectura, query = sentencias
            proyeccion, origen = lectura.split('FROM')
            proyeccion = re.sub(r'@(\w+)\s*=\s*(\w+)', r'\2 AS \1', proyeccion)
            fila = self.db.execute(proyeccion + 'FROM' + origen, params).fetchone()
            self.assertIsNotNone(fila)
            params.update(dict(fila))
        else:
            query, = sentencias
        return self.db.execute(query, params).fetchall()

    def comprobar(self, alojamiento, servicios):
        detalle, = self.consulta('ConsultarSaldo', id_reserva=1)
        self.assertEqual({'id_reserva': 1, 'total_alojamiento': 10001, 'pagado_alojamiento': 10001 - alojamiento,
                          'saldo_alojamiento': alojamiento, 'total_servicios': 551, 'pagado_servicios': 551 - servicios,
                          'saldo_servicios': servicios, 'total_pendiente': alojamiento + servicios}, dict(detalle))
        for nombre, params in [('Listar', {}), ('ListarPorEstado', {'estado': 'CHECKIN'}),
                               ('ListarPorFechas', {'fecha_desde': 3, 'fecha_hasta': 3}),
                               ('ListarPorHuesped', {'id_huesped': 1})]:
            with self.subTest(listado=nombre):
                fila, = [r for r in self.consulta(nombre, **params) if r['id_reserva'] == 1]
                for columna, esperado in [('saldo_alojamiento', alojamiento), ('saldo_servicios', servicios)]:
                    self.assertEqual(esperado, detalle[columna])
                    self.assertEqual(esperado, fila[columna])

    def test_parciales_reembolsos_y_consumos_sin_multiplicar_habitaciones(self):
        self.comprobar(8602, 500)
        self.db.execute("UPDATE Pagos SET estado='REEMBOLSADO' WHERE monto IN (99,51)")
        self.comprobar(8701, 551)
        self.db.execute("UPDATE Pagos SET estado='APROBADO' WHERE estado='PENDIENTE'")
        self.comprobar(701, 551)

    def test_filtros_reserva_sin_servicios_y_sin_habitaciones(self):
        fila, = self.consulta('ListarPorFechas', fecha_desde=4, fecha_hasta=4)
        self.assertEqual((2, 'Sin asignar', 4000, 0), tuple(fila[c] for c in
                         ('id_reserva', 'habitaciones', 'saldo_alojamiento', 'saldo_servicios')))
        self.assertEqual([], self.consulta('ListarPorEstado', estado='FINALIZADA'))
        self.assertEqual([], self.consulta('ListarPorHuesped', id_huesped=3))

    def test_consultar_saldo_rechaza_antes_del_primer_resultado(self):
        cuerpo = self.sql['sp_Reserva_ConsultarSaldo']
        antes, despues = cuerpo.split("IF @@ROWCOUNT = 0 THROW 50020, 'La reserva no existe.', 1;")
        lecturas = re.findall(r'\bSELECT\s+(.*?);', antes, re.S)
        self.assertEqual(1, len(lecturas))
        proyeccion, origen = lecturas[0].split('FROM')
        for asignacion in proyeccion.split(','):
            self.assertRegex(asignacion.strip(), r'^@\w+\s*=\s*\w+$')
        self.assertEqual('dbo.vw_Reserva_GestionConSaldos WHERE id_reserva = @id_reserva', origen.strip())
        for id_reserva in (-1, None):
            with self.subTest(id_reserva=id_reserva):
                self.assertIsNone(self.db.execute('SELECT id_reserva FROM ' + origen.replace('dbo.', ''),
                                                  {'id_reserva': id_reserva}).fetchone())
        self.assertTrue(despues.lstrip().startswith('SELECT '))
        self.assertNotIn('FROM', despues)

    def test_contratos_originales_identificados_antes_de_alterar(self):
        base = (SQL / 'Procedimientos_Almacenados.sql').read_text(encoding='utf-8-sig')
        self.assertEqual(6, len(self.sql))
        for nombre, cuerpo in self.sql.items():
            if nombre.startswith('sp_'):
                anterior = re.search(rf'(?ms)^CREATE OR ALTER PROCEDURE ({nombre}\b.*?)^GO\s*$', base)[1].strip()
                firma = hashlib.sha256(anterior.encode('utf-16le')).hexdigest()
                self.assertRegex(SCRIPT, rf"(?s)N'{nombre}', 'P', .*?0x{firma}")
                self.assertNotRegex(cuerpo, r'(?i)\b(INSERT|DELETE|UPDATE|MERGE)\b')
        self.assertLess(SCRIPT.index('THROW 52004'), SCRIPT.index('EXEC sys.sp_executesql'))
        self.assertIn('ROLLBACK', SCRIPT)
        self.assertIn('sys.crypt_properties', SCRIPT)
