import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Ayuda (en el engrane): cómo pasar las notas de voz (.txt) del celular a la laptop.
class AyudaPage extends StatelessWidget {
  const AyudaPage({super.key});

  static const _carpeta =
      '/sdcard/Android/data/cloud.huitzil.agrupa_paquetes/files/Notas';

  static const _comandos = [
    ('La nota más nueva', 'python3 ~/chumino/traer_nota.py'),
    ('Las 3 más nuevas (cambia el número)', 'python3 ~/chumino/traer_nota.py 3'),
    ('Todas las notas', 'python3 ~/chumino/traer_nota.py todas'),
    ('Ver qué notas hay en el celular', "adb shell ls '$_carpeta'"),
    ('Copiar la carpeta completa a mano', "adb pull '$_carpeta' ~/chumino/"),
  ];

  Widget _comando(BuildContext context, String titulo, String cmd) {
    return Card(
      child: ListTile(
        title: Text(titulo),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: SelectableText(cmd,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.copy),
          tooltip: 'Copiar',
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: cmd));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Comando copiado')));
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ayuda')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Pasar notas de voz a la laptop', style: t.titleMedium),
          const SizedBox(height: 8),
          const Text(
            '1. Conecta el celular a la laptop por USB (con depuración USB prendida).\n'
            '2. En la terminal de la laptop corre uno de estos comandos.\n'
            '3. Las notas (.txt) quedan en la carpeta ~/chumino de la laptop. '
            'En el celular no se borran; si ya existe una con el mismo nombre, se reemplaza.',
          ),
          const SizedBox(height: 12),
          for (final (titulo, cmd) in _comandos) _comando(context, titulo, cmd),
          const SizedBox(height: 12),
          Text('Dónde están en el celular', style: t.titleMedium),
          const SizedBox(height: 6),
          const SelectableText(_carpeta,
              style: TextStyle(fontFamily: 'monospace', fontSize: 13)),
          const SizedBox(height: 12),
          const Text(
            'Si dice "No hay celular conectado por adb": desconecta y vuelve a conectar el cable, '
            'y acepta en el celular el aviso "¿Permitir depuración USB?".',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
