"""Comprueba la vista real de ocupación sobre datos en memoria y los contratos del paso 12."""
import hashlib
import re
import sqlite3
import unittest
from pathlib import Path

BASE = Path(__file__).resolve().parents[1] / 'base de datos HotelTramonto'
SCRIPT = (BASE / 'servicios-habitaciones/12_EstadoHabitacionOcupada.sql').read_text(encoding='utf-8')
MODULOS = {nombre: (cuerpo.replace("''", "'"), firma) for nombre, cuerpo, firma in re.findall(
    r"INSERT @modulos VALUES \(\d+, N'(\w+)', '[VP]', N'((?:''|[^'])*)', (NULL|0x[0-9a-f]+), (?:NULL|0x[0-9a-f]+)\);", SCRIPT)}


class OcupacionHabitaciones(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.executescript("""
            CREATE TABLE Habitaciones(id_habitacion, tipo_habitacion, piso, numero, estado, activo);
            CREATE TABLE TiposHabitacion(id_tipoHabitacion,nombre);
            CREATE TABLE DetalleReservas(id_reserva,id_habitacion);
            CREATE TABLE Reservas(id_reserva,estado,fecha_checkout);
            INSERT INTO TiposHabitacion VALUES (1,'Doble');
            INSERT INTO Habitaciones VALUES (1,1,0,'101','DISPONIBLE',1),(2,1,1,'102','OCUPADA',1),
                (3,1,2,'103','OCUPADO',1),(4,1,2,'104','MANTENIMIENTO',1),(5,1,2,'105','DISPONIBLE',0);
            INSERT INTO Reservas VALUES (1,'CHECKIN',NULL),(2,'CONFIRMADA',NULL),
                (3,'FINALIZADA','2026-11-01'),(4,'CHECKIN','2026-11-01'),(5,'CHECKIN',NULL);
            INSERT INTO DetalleReservas VALUES (1,1),(2,4),(3,4),(4,4),(5,1);
        """)
        vista = MODULOS['vw_Habitacion_Ocupacion'][0].replace('dbo.', '')
        self.db.execute('CREATE VIEW vw_Habitacion_Ocupacion ' + vista)

    def listado(self):
        select = re.search(r'SELECT .*?;', MODULOS['sp_Habitacion_Listar'][0], re.S)[0]
        return self.db.execute(select.replace('dbo.', '')).fetchall()

    def test_catalogo_o_estadia_abierta_y_solo_habitaciones_activas(self):
        filas = self.listado()
        self.assertEqual([(1, 1), (2, 1), (3, 1), (4, 0)], [(r[0], r[-1]) for r in filas])
        self.assertEqual('DISPONIBLE', filas[0][5])

    def test_ultimo_checkout_quita_bloqueo_sin_cambiar_el_catalogo(self):
        for reserva, bloqueo in ((1, 1), (5, 0)):
            self.db.execute("UPDATE Reservas SET estado='FINALIZADA',fecha_checkout=1 WHERE id_reserva=?", (reserva,))
            self.assertEqual(('DISPONIBLE', 1, bloqueo), self.listado()[0][5:])

    def test_formato_revisado_de_listar_exige_el_filtro_de_activas(self):
        helper = (BASE.parent / 'tools/Probar-LecturasSql.ps1').read_text(encoding='utf-8-sig')
        contrato = re.search(r"\$real=@'\nCREATE PROCEDURE (sp_Habitacion_Listar.*?)\n'@", helper, re.S)[1]
        for buscar, esperado in (("WHERE H.activo = 1", True), ("WHERE H.activo = 0", False), ("", False)):
            variante = contrato.replace("WHERE H.activo = 1", buscar)
            firma = '0x' + hashlib.sha256(variante.encode('utf-16le')).hexdigest()
            self.assertEqual(esperado, firma in SCRIPT)

    def test_firmas_historicas_y_transaccion_de_escritura(self):
        base = (BASE / 'Procedimientos_Almacenados.sql').read_text(encoding='utf-8-sig')
        for nombre in ('sp_Habitacion_Listar', 'sp_Habitacion_Modificar'):
            original = re.search(r'(?ms)^CREATE OR ALTER PROCEDURE (' + nombre + r'\b.*?)^GO\s*$', base)[1].strip()
            self.assertEqual('0x' + hashlib.sha256(original.encode('utf-16le')).hexdigest(), MODULOS[nombre][1])
        cambio = MODULOS['sp_Habitacion_Modificar'][0]
        posiciones = [cambio.index(fragmento) for fragmento in ('BEGIN TRANSACTION', 'UPDLOCK, HOLDLOCK',
                       'IF @estado <> @anterior', 'vw_Habitacion_Ocupacion WITH (HOLDLOCK)', 'THROW 52107',
                       'UPDATE dbo.Habitaciones', 'IF @propia = 1 COMMIT')]
        self.assertEqual(sorted(posiciones), posiciones)
        self.assertIn('IF @propia = 1 AND XACT_STATE() <> 0 ROLLBACK;', cambio)
        self.assertLess(SCRIPT.index('THROW 52104'), SCRIPT.index('EXEC sys.sp_executesql'))
