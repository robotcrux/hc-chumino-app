import 'package:flutter_test/flutter_test.dart';
import 'package:agrupa_paquetes/interprete.dart';

void main() {
  const abcd = ['A', 'B', 'C', 'D'];

  test('dictados típicos', () {
    expect(interpretar('1 al a 2 al d 5 c', abcd), {1: 'A', 2: 'D', 5: 'C'});
    expect(interpretar('uno a la a, dos a la de, cinco ce', abcd), {1: 'A', 2: 'D', 5: 'C'});
    expect(interpretar('1a 2d 5c', abcd), {1: 'A', 2: 'D', 5: 'C'});
    expect(interpretar('12 al be y 7 a la a', abcd), {12: 'B', 7: 'A'});
    expect(interpretar('treinta y cinco ce', abcd), {35: 'C'});
    expect(interpretar('hola', abcd), isEmpty);
  });

  test('grupos configurados', () {
    expect(interpretar('3 efe 4 ve', ['A', 'B', 'F']), {3: 'F', 4: 'B'});
    expect(interpretar('3 ve', ['B', 'V']), {3: 'V'});
    expect(interpretar('8 rojo 9 azul', ['ROJO', 'AZUL']), {8: 'ROJO', 9: 'AZUL'});
    // E no configurado: no se toma como grupo
    expect(interpretar('2 e', abcd), isEmpty);
  });
}
