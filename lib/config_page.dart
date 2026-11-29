import 'package:flutter/material.dart';

import 'almacen.dart';
import 'ayuda_page.dart';

class ConfigPage extends StatefulWidget {
  final Almacen almacen;
  const ConfigPage({super.key, required this.almacen});

  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  late final List<String> _grupos = [...widget.almacen.grupos];
  late final _articulos =
      TextEditingController(text: '${widget.almacen.articulos}');
  final _nuevo = TextEditingController();

  void _agregar(String nombre) {
    final n = nombre.trim().toUpperCase();
    if (n.isEmpty || n.contains(' ') || _grupos.contains(n)) return;
    setState(() => _grupos.add(n));
    _nuevo.clear();
  }

  String _siguienteLetra() {
    for (final c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')) {
      if (!_grupos.contains(c)) return c;
    }
    return '';
  }

  void _guardar() {
    final n = int.tryParse(_articulos.text.trim());
    if (n == null || n < 1 || _grupos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Pon al menos 1 artículo y 1 grupo')));
      return;
    }
    widget.almacen.configurar(_grupos, n);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuración'),
        actions: [
          TextButton(onPressed: _guardar, child: const Text('Guardar')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _articulos,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Número de artículos',
              helperText: 'Random arma del 1 a este número',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          Text('Grupos (${_grupos.length})',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nuevo,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    hintText: 'Letra o palabra (sin espacios)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: _agregar,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: () => _agregar(_nuevo.text),
                  child: const Text('Agregar')),
            ],
          ),
          const SizedBox(height: 8),
          if (_siguienteLetra().isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: Text('Agregar ${_siguienteLetra()}'),
                onPressed: () => _agregar(_siguienteLetra()),
              ),
            ),
          const SizedBox(height: 8),
          for (var i = 0; i < _grupos.length; i++)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: widget.almacen.colorPorIndice(i),
                  child: Text(_grupos[i].substring(0, 1),
                      style: const TextStyle(color: Colors.white)),
                ),
                title: Text(_grupos[i], style: const TextStyle(fontSize: 20)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => _grupos.removeAt(i)),
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'Al guardar, se quitan del armado los artículos de grupos borrados '
            'o con número mayor al total.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('Ayuda'),
              subtitle: const Text('Pasar las notas de voz a la laptop'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const AyudaPage())),
            ),
          ),
        ],
      ),
    );
  }
}
