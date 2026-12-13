"""Comprueba el contrato de reversión publicado sin acceder a SQL Server."""
import re
import sqlite3
import unittest
from pathlib import Path

from verificar_permisos_formularios import body

ROOT = Path(__file__).resolve().parents[1]
SQL = (ROOT / 'base de datos HotelTramonto/servicios-habitaciones/13_DeshacerCheckIn.sql').read_text()
PROC = re.search(r"DECLARE @contrato nvarchar\(max\) = N'((?:''|[^'])*)';", SQL)[1].replace("''", "'")


class DeshacerCheckIn(unittest.TestCase):
    def test_mutacion_solo_de_estado_y_fecha_en_la_reserva_seleccionada(self):
        update = re.search(r'(UPDATE dbo.Reservas SET [^\n]+)\n\s*OUTPUT [^\n]+\n\s*(WHERE [^;]+);', PROC)
        sentencia = ' '.join(update.groups()).replace('dbo.', '')
        with sqlite3.connect(':memory:') as db:
            db.executescript("""
                CREATE TABLE Reservas (id_reserva, estado, fecha_checkin, fecha_checkout);
                INSERT INTO Reservas VALUES (1,'CHECKIN',9,NULL),(2,'CHECKIN',8,11),
                    (3,'CONFIRMADA',NULL,NULL),(4,'CHECKIN',7,NULL);
            """)
            for reserva, cambios in ((2, 0), (3, 0), (-1, 0), (1, 1), (1, 0)):
                self.assertEqual(cambios, db.execute(sentencia, {'id_reserva': reserva}).rowcount)
            self.assertEqual([(1, 'CONFIRMADA', None, None), (2, 'CHECKIN', 8, 11),
                              (3, 'CONFIRMADA', None, None), (4, 'CHECKIN', 7, None)],
                             db.execute('SELECT * FROM Reservas ORDER BY id_reserva').fetchall())
        self.assertEqual(['UPDATE dbo.Reservas'], re.findall(r'(?im)^\s*((?:INSERT|UPDATE|DELETE|MERGE)\s+dbo\.\w+)', PROC))

    def test_bloqueos_y_rechazos_preceden_a_la_escritura(self):
        orden = ['IF @@TRANCOUNT <> 0', 'BEGIN TRANSACTION', "N'HotelTramonto:reserva:'",
                 'sys.sp_getapplock', "@LockOwner='Transaction'", 'IF @bloqueo < 0',
                 'dbo.Reservas WITH (UPDLOCK, HOLDLOCK)', 'THROW 50040', "@estado <> 'CHECKIN'", 'THROW 50041',
                 'IF @cierre IS NOT NULL', 'THROW 50042',
                 'FROM dbo.DetalleServicios WITH (HOLDLOCK) WHERE id_reserva = @id_reserva)',
                 'THROW 50043', 'UPDATE dbo.Reservas', 'COMMIT;', 'FROM @resultado;', 'ROLLBACK;', 'THROW;']
        posiciones = [PROC.index(texto) for texto in orden]
        self.assertEqual(sorted(posiciones), posiciones)

    def test_formulario_confirma_y_negocio_exige_rol(self):
        form = (ROOT / 'HotelTramonto.Presentacion/FormReservas.cs').read_text()
        handler = body(form, 'btnDeshacerCheckIn_Click')
        self.assertLess(handler.index('confirmacion != DialogResult.Yes'), handler.index('negocio.DeshacerCheckIn('))
        self.assertLess(handler.index('negocio.DeshacerCheckIn('), handler.index('CargarReservas()'))
        negocio = body((ROOT / 'HotelTramonto.Negocios/ReservaNegocios.cs').read_text(), 'DeshacerCheckIn')
        self.assertLess(negocio.index('PermisosOperacion.Exigir(rol)'), negocio.index('reservaDatos.DeshacerCheckIn'))
        verificar = (ROOT / 'base de datos HotelTramonto/acceso-operativo/02_Verificar.sql').read_text()
        self.assertIn("(N'dbo.sp_Reserva_DeshacerCheckIn')", verificar)
