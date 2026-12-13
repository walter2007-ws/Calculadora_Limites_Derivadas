import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:image_picker/image_picker.dart';

import 'calculo.dart';
import 'cliente_ia.dart';

const String _claveGemini = String.fromEnvironment('GEMINI_API_KEY');
const String _modelo = 'gemini-3.5-flash-lite';

const String _fuenteMath = 'serif';

enum Modo { derivada, pasos, definicion, limite }

void main() => runApp(const DerivadasApp());

class DerivadasApp extends StatelessWidget {
  const DerivadasApp({super.key});

  ThemeData _tema(Brightness brillo) {
    final oscuro = brillo == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF2B3A67),
        brightness: brillo,
      ),
      scaffoldBackgroundColor:
          oscuro ? const Color(0xFF12151F) : const Color(0xFFF4F6FA),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Derivadas',
      debugShowCheckedModeBanner: false,
      theme: _tema(Brightness.light),
      darkTheme: _tema(Brightness.dark),
      home: const Pantalla(),
    );
  }
}

class _Marcador {
  static bool _oscuro(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;

  static Color fondo(BuildContext c) =>
      _oscuro(c) ? const Color(0xFF4A4220) : const Color(0xFFFFE680);

  static Color texto(BuildContext c) =>
      _oscuro(c) ? const Color(0xFFFFE680) : const Color(0xFF1B2230);
}

bool _envuelto(String t) {
  if (t.length < 2 || t[0] != '(' || t[t.length - 1] != ')') return false;
  var prof = 0;
  for (var i = 0; i < t.length; i++) {
    if (t[i] == '(') {
      prof++;
    } else if (t[i] == ')') {
      prof--;
      if (prof == 0 && i < t.length - 1) return false;
    }
  }
  return true;
}

String _bonito(String s) {
  var t = s.trim();
  while (_envuelto(t)) {
    t = t.substring(1, t.length - 1);
  }
  return t.replaceAll('*', '·');
}

String? _fraccionTex(double v) {
  if (v.isNaN || v.isInfinite) return null;
  if (v == v.roundToDouble()) return v.toInt().toString();
  final neg = v < 0;
  final x = v.abs();
  var h0 = 0, h1 = 1, k0 = 1, k1 = 0;
  var y = x;
  for (var i = 0; i < 12; i++) {
    final a = y.floor();
    final h2 = a * h1 + h0, k2 = a * k1 + k0;
    h0 = h1;
    h1 = h2;
    k0 = k1;
    k1 = k2;
    if ((x - h1 / k1).abs() < 1e-5 * (1 + x)) break;
    final f = y - a;
    if (f < 1e-12) break;
    y = 1 / f;
  }
  if (k1 > 1000 || (x - h1 / k1).abs() > 1e-5 * (1 + x)) return null;
  if (k1 == 1) return '${neg ? '-' : ''}$h1';
  return '${neg ? '-' : ''}\\frac{$h1}{$k1}';
}

String _texLimite(String veredicto) {
  final s = veredicto.replaceFirst('L = ', '').trim();
  if (s == '+∞') return r'+\infty';
  if (s == '-∞') return r'-\infty';
  final v = double.tryParse(s);
  return (v == null ? null : _fraccionTex(v)) ?? s;
}

Widget _cajaLimite(
  String tex, {
  required Color borde,
  required Color fondo,
  required Color texto,
}) {
  return Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: fondo,
        border: Border.all(color: borde, width: 2.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: _Formula(tex, tam: 32, color: texto, alterno: tex),
    ),
  );
}

class _Formula extends StatelessWidget {
  const _Formula(
    this.tex, {
    required this.tam,
    required this.color,
    required this.alterno,
  });

  final String tex;
  final double tam;
  final Color color;
  final String alterno;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Math.tex(
        tex,
        textStyle: TextStyle(fontSize: tam, color: color),
        onErrorFallback: (_) => Text(
          alterno,
          style: TextStyle(
            fontFamily: _fuenteMath,
            fontSize: tam * 0.8,
            color: color,
          ),
        ),
      ),
    );
  }
}

class Pantalla extends StatefulWidget {
  const Pantalla({super.key});

  @override
  State<Pantalla> createState() => _PantallaState();
}

class _PantallaState extends State<Pantalla> {
  final _fx = TextEditingController(text: 'x^3 + 2x');
  final _x0 = TextEditingController(text: '0.5');
  final _a = TextEditingController(text: '0');
  LadoLimite _lado = LadoLimite.ambos;
  final _fxFoco = FocusNode();

  Modo _modo = Modo.derivada;
  bool _leyendo = false;
  Uint8List? _foto;

  String? _latexFuncion;
  bool _latexInvalido = false;

  String? _resultado;
  String? _error;
  Modo _modoResultado = Modo.derivada;
  String _exprResultado = '';
  String? _latexEntradaRes;
  String? _latexDerivRes;

  static const List<(String, int)> _teclas = [
    ('x', 0), ('^', 0), ('(', 0), (')', 0),
    ('+', 0), ('-', 0), ('*', 0), ('/', 0),
    ('pi', 0), ('e', 0),
    ('sin()', 1), ('cos()', 1), ('tan()', 1),
    ('ln()', 1), ('log()', 1), ('sqrt()', 1),
    ('abs()', 1), ('exp()', 1),
  ];

  static const List<String> _ejemplos = [
    'x^3 + 2x',
    'sin(x^2)',
    'x*sin(x)',
    'ln(x)/x',
    'e^x * cos(x)',
  ];

  @override
  void initState() {
    super.initState();
    _calcularVista();
    _fx.addListener(() {
      if (_calcularVista()) setState(() {});
    });
  }

  @override
  void dispose() {
    _fx.dispose();
    _x0.dispose();
    _a.dispose();
    _fxFoco.dispose();
    super.dispose();
  }

  bool _calcularVista() {
    final texto = _fx.text.trim();
    String? nuevo = _latexFuncion;
    var invalido = false;

    if (texto.isEmpty) {
      nuevo = null;
    } else {
      try {
        nuevo = Calculo.latex(texto);
      } on CalculoException {
        invalido = true;
      }
    }

    final cambio = nuevo != _latexFuncion || invalido != _latexInvalido;
    _latexFuncion = nuevo;
    _latexInvalido = invalido;
    return cambio;
  }

  void _insertar(String t, {int retroceso = 0}) {
    final sel = _fx.selection;
    final texto = _fx.text;
    final ini = sel.isValid ? sel.start : texto.length;
    final fin = sel.isValid ? sel.end : texto.length;
    _fx.value = TextEditingValue(
      text: texto.replaceRange(ini, fin, t),
      selection: TextSelection.collapsed(offset: ini + t.length - retroceso),
    );
    _fxFoco.requestFocus();
  }

  double? _parsearPunto(String t) {
    final s = t.trim().toLowerCase().replaceAll(',', '.').replaceAll('−', '-');
    const mas = ['inf', '+inf', '∞', '+∞', 'infinito', '+infinito'];
    const menos = ['-inf', '-∞', '-infinito'];
    if (mas.contains(s)) return double.infinity;
    if (menos.contains(s)) return double.negativeInfinity;
    return double.tryParse(s);
  }

  void _calcular() {
    FocusScope.of(context).unfocus();
    final expr = _fx.text.trim();
    if (expr.isEmpty) {
      setState(() {
        _error = 'Escribe una función o toma una foto.';
        _resultado = null;
      });
      return;
    }
    try {
      late final String r;
      switch (_modo) {
        case Modo.derivada:
          r = Calculo.derivar(expr);
        case Modo.pasos:
          r = Calculo.pasos(expr);
        case Modo.definicion:
          final x0 = double.tryParse(_x0.text.trim().replaceAll(',', '.'));
          if (x0 == null) {
            throw CalculoException('El valor de x0 no es un número válido.');
          }
          r = Calculo.definicion(expr, x0);
        case Modo.limite:
          final a = _parsearPunto(_a.text);
          if (a == null) {
            throw CalculoException(
                'El valor de "x tiende a" no es válido. Usa un número, inf o -inf.');
          }
          final pasosLim = a.isInfinite ? Calculo.limitePasos(expr, a) : '';
          r = pasosLim.isNotEmpty ? pasosLim : Calculo.limite(expr, a, _lado);
      }

      String? latIn;
      String? latDer;
      try {
        latIn = Calculo.latex(expr);
        if (_modo == Modo.derivada || _modo == Modo.pasos) {
          latDer = Calculo.derivadaLatex(expr);
        }
      } on CalculoException {
      }

      setState(() {
        _resultado = r;
        _error = null;
        _modoResultado = _modo;
        _exprResultado = expr;
        _latexEntradaRes = latIn;
        _latexDerivRes = latDer;
      });
    } on CalculoException catch (e) {
      setState(() {
        _error = e.mensaje;
        _resultado = null;
      });
    }
  }

  Future<void> _leerImagen(ImageSource fuente) async {
    final foto = await ImagePicker().pickImage(source: fuente);
    if (foto == null) return;

    setState(() {
      _leyendo = true;
      _error = null;
    });
    try {
      final Uint8List? bytes = await FlutterImageCompress.compressWithFile(
        foto.path,
        minWidth: 1500,
        minHeight: 1500,
        quality: 80,
      );
      if (bytes == null) throw Exception('No se pudo procesar la imagen.');

      final ej = await ClienteIA(apiKey: _claveGemini, modelo: _modelo)
          .leerEjercicio(bytes);

      if (!mounted) return;
      _fx.text = ej.expresion;
      setState(() {
        _foto = bytes;
        _resultado = null;
        switch (ej.tipo) {
          case 'limite':
            _modo = Modo.limite;
            final a = ej.x0!;
            _a.text = a.isInfinite
                ? (a > 0 ? 'inf' : '-inf')
                : (a % 1 == 0 ? a.toInt().toString() : a.toString());
          case 'derivada':
            if (_modo == Modo.limite) _modo = Modo.derivada;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _resultado = null;
      });
    } finally {
      if (mounted) setState(() => _leyendo = false);
    }
  }

  void _usarEjemplo(String e) {
    _fx.text = e;
    setState(() => _foto = null);
    _calcular();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Límites y Derivadas',
          style: TextStyle(
            fontFamily: _fuenteMath,
            fontWeight: FontWeight.w700,
            fontSize: 26,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _seccionFuncion(cs),
            const SizedBox(height: 18),
            _seccionModo(cs),
            const SizedBox(height: 20),
            _zonaResultado(cs),
          ],
        ),
      ),
    );
  }

  Widget _vistaPrevia(ColorScheme cs) {
    final Widget contenido;
    if (_latexFuncion == null) {
      contenido = Text(
        _latexInvalido
            ? 'Expresión incompleta o no válida'
            : 'Aquí verás tu función con notación matemática',
        style: TextStyle(color: cs.onSurfaceVariant),
      );
    } else {
      contenido = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Opacity(
            opacity: _latexInvalido ? 0.4 : 1,
            child: _Formula(
              'f(x) = $_latexFuncion',
              tam: 26,
              color: cs.onSurface,
              alterno: 'f(x) = ${_fx.text.trim()}',
            ),
          ),
          if (_latexInvalido)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Expresión incompleta o no válida',
                style: TextStyle(color: cs.error, fontSize: 12),
              ),
            ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 84),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: contenido,
    );
  }

  Widget _seccionFuncion(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _fx,
          focusNode: _fxFoco,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _calcular(),
          style: const TextStyle(fontFamily: _fuenteMath, fontSize: 22),
          decoration: InputDecoration(
            labelText: 'Función',
            prefixText: 'f(x) = ',
            prefixStyle: TextStyle(
              fontFamily: _fuenteMath,
              fontSize: 22,
              color: cs.onSurfaceVariant,
            ),
            filled: true,
            fillColor: cs.surfaceContainerLowest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            suffixIcon: IconButton(
              tooltip: 'Borrar',
              icon: const Icon(Icons.close),
              onPressed: () {
                _fx.clear();
                setState(() {
                  _foto = null;
                  _resultado = null;
                  _error = null;
                });
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        _vistaPrevia(cs),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in _teclas)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(
                      t.$1,
                      style: const TextStyle(fontFamily: _fuenteMath, fontSize: 15),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _insertar(t.$1, retroceso: t.$2),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    _leyendo ? null : () => _leerImagen(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Tomar foto'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    _leyendo ? null : () => _leerImagen(ImageSource.gallery),
                icon: const Icon(Icons.photo_outlined),
                label: const Text('Galería'),
              ),
            ),
          ],
        ),
        if (_leyendo) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 6),
          Text(
            'Leyendo la función de la imagen…',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ] else if (_foto != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(_foto!, width: 56, height: 56, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Función leída de la foto. Revísala antes de calcular.',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _camposLimite(ColorScheme cs) {
    final infinito = _parsearPunto(_a.text)?.isInfinite ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _a,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _calcular(),
          keyboardType: TextInputType.text,
          decoration: InputDecoration(
            labelText: 'x tiende a',
            helperText: 'Un número, inf o -inf',
            filled: true,
            fillColor: cs.surfaceContainerLowest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (txt, valor) in const [('+∞', 'inf'), ('−∞', '-inf')])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(
                  label: Text(
                    txt,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => setState(() => _a.text = valor),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Opacity(
          opacity: infinito ? 0.4 : 1,
          child: IgnorePointer(
            ignoring: infinito,
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<LadoLimite>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: LadoLimite.izquierdo,
                    label: Text('Izquierda'),
                  ),
                  ButtonSegment(value: LadoLimite.ambos, label: Text('Ambos')),
                  ButtonSegment(
                    value: LadoLimite.derecho,
                    label: Text('Derecha'),
                  ),
                ],
                selected: {_lado},
                onSelectionChanged: (s) => setState(() => _lado = s.first),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _seccionModo(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<Modo>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 2),
          ),
          segments: [
            for (final (m, etiqueta) in const [
              (Modo.derivada, 'Derivada'),
              (Modo.pasos, 'Pasos'),
              (Modo.definicion, 'Definición'),
              (Modo.limite, 'Límite'),
            ])
              ButtonSegment(
                value: m,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(etiqueta, maxLines: 1, softWrap: false),
                ),
              ),
          ],
          selected: {_modo},
          onSelectionChanged: (s) {
            setState(() => _modo = s.first);
            if (_resultado != null || _error != null) _calcular();
          },
        ),
        if (_modo == Modo.definicion) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _x0,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onSubmitted: (_) => _calcular(),
            decoration: InputDecoration(
              labelText: 'Punto x0',
              helperText: 'Se calcula el límite del cociente incremental en x0.',
              filled: true,
              fillColor: cs.surfaceContainerLowest,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: cs.outlineVariant),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: cs.outlineVariant),
              ),
            ),
          ),
        ],
        if (_modo == Modo.limite) ...[
          const SizedBox(height: 12),
          _camposLimite(cs),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _leyendo ? null : _calcular,
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('Calcular', style: TextStyle(fontSize: 16)),
          ),
        ),
      ],
    );
  }

  Widget _zonaResultado(ColorScheme cs) {
    if (_error != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: cs.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error!,
                    style: TextStyle(
                      color: cs.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Corrige la función en el campo de arriba y vuelve a calcular.',
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (_resultado != null) {
      return _TarjetaResultado(
        modo: _modoResultado,
        expr: _exprResultado,
        texto: _resultado!,
        latexEntrada: _latexEntradaRes,
        latexDerivada: _latexDerivRes,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Prueba con',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final e in _ejemplos)
              ActionChip(
                label: Text(
                  _bonito(e),
                  style: const TextStyle(fontFamily: _fuenteMath, fontSize: 15),
                ),
                onPressed: () => _usarEjemplo(e),
              ),
          ],
        ),
      ],
    );
  }
}

class _TarjetaResultado extends StatelessWidget {
  const _TarjetaResultado({
    required this.modo,
    required this.expr,
    required this.texto,
    required this.latexEntrada,
    required this.latexDerivada,
  });

  final Modo modo;
  final String expr;
  final String texto;
  final String? latexEntrada;
  final String? latexDerivada;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final titulo = switch (modo) {
      Modo.derivada => 'Derivada',
      Modo.pasos => 'Resolución paso a paso',
      Modo.definicion => 'Derivada por definición',
      Modo.limite => 'Límite',
    };
    final paraCopiar = _textoParaCopiar();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    titulo,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (latexDerivada != null)
                  IconButton(
                    tooltip: 'Copiar LaTeX',
                    icon: const Icon(Icons.data_object),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: latexDerivada!));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('LaTeX copiado')),
                      );
                    },
                  ),
                IconButton(
                  tooltip: 'Copiar',
                  icon: const Icon(Icons.copy_rounded),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: paraCopiar));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Resultado copiado')),
                    );
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: latexEntrada != null
                  ? _Formula(
                      'f(x) = $latexEntrada',
                      tam: 20,
                      color: cs.onSurfaceVariant,
                      alterno: 'f(x) = ${_bonito(expr)}',
                    )
                  : Text(
                      'f(x) = ${_bonito(expr)}',
                      style: TextStyle(
                        fontFamily: _fuenteMath,
                        fontSize: 16,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: switch (modo) {
                Modo.derivada => _respuesta(context, "f'(x) = ${_bonito(texto)}"),
                Modo.pasos => _cuerpoPasos(context),
                Modo.limite when texto.contains('\t') =>
                  _cuerpoPasos(context, limite: true),
                Modo.definicion || Modo.limite => _cuerpoDefinicion(context),
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _respuesta(BuildContext context, String plano) {
    final color = _Marcador.texto(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _Marcador.fondo(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: latexDerivada != null
          ? _Formula(
              "f'(x) = $latexDerivada",
              tam: 26,
              color: color,
              alterno: plano,
            )
          : Text(
              plano,
              style: TextStyle(
                fontFamily: _fuenteMath,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
    );
  }

  String _textoParaCopiar() {
    if (modo == Modo.derivada) return _bonito(texto);
    final esPasos =
        modo == Modo.pasos || (modo == Modo.limite && texto.contains('\t'));
    if (!esPasos) return texto;
    final b = StringBuffer();
    for (final l in texto.split('\n')) {
      final c = l.split('\t');
      if (c.length < 4) continue;
      final sangria = '  ' * (int.tryParse(c[0]) ?? 0);
      b.writeln('$sangria${c[2]}: ${c[3]}');
    }
    return b.toString().trim();
  }

  Widget _respuestaTex(BuildContext context, String tex) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _Marcador.fondo(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: _Formula(
        tex,
        tam: 26,
        color: _Marcador.texto(context),
        alterno: tex,
      ),
    );
  }

  Widget _recuadroLimite(BuildContext context, String tex) {
    final cs = Theme.of(context).colorScheme;
    return _cajaLimite(
      tex,
      borde: cs.error,
      fondo: cs.surfaceContainerLowest,
      texto: cs.onSurface,
    );
  }

  Widget _cuerpoPasos(BuildContext context, {bool limite = false}) {
    final cs = Theme.of(context).colorScheme;
    final pasos = <Widget>[];
    String? finalTex;

    for (final linea in texto.split('\n')) {
      if (linea.trim().isEmpty) continue;
      final c = linea.split('\t');
      if (c.length < 4) continue;

      final nivel = int.tryParse(c[0]) ?? 0;
      final tipo = c[1];
      final etiqueta = c[2];
      final tex = c[3];

      if (tipo == 'final') {
        finalTex = tex;
        continue;
      }

      final esRegla = tipo == 'regla';
      final esResultado = etiqueta == 'Resultado';
      final colorEtiqueta = esRegla
          ? cs.primary
          : esResultado
              ? cs.tertiary
              : cs.onSurface;

      pasos.add(
        Container(
          margin: EdgeInsets.only(left: nivel * 12.0, top: 8),
          padding: EdgeInsets.only(left: nivel > 0 ? 10 : 0),
          decoration: nivel > 0
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(color: cs.outlineVariant, width: 2),
                  ),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: esRegla ||
                          esResultado ||
                          etiqueta.startsWith('Derivamos')
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: colorEtiqueta,
                ),
              ),
              const SizedBox(height: 2),
              _Formula(
                tex,
                tam: esRegla ? 17 : 19,
                color: cs.onSurface,
                alterno: tex,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...pasos,
        if (finalTex != null) ...[
          const SizedBox(height: 16),
          if (limite) ...[
            Text(
              'Resultado',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: cs.primary,
              ),
            ),
            const SizedBox(height: 8),
            _recuadroLimite(context, finalTex),
          ] else
            _respuestaTex(context, finalTex),
        ],
      ],
    );
  }

  Widget _cuerpoDefinicion(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lineas = texto.split('\n');
    final idx = lineas.indexWhere((l) => l.startsWith('Resultado:'));
    if (idx == -1) return _tablaMono(texto);

    final veredicto = lineas[idx].replaceFirst('Resultado: ', '');
    var motivo = '';
    for (var i = idx + 1; i < lineas.length; i++) {
      if (lineas[i].trim().isNotEmpty) {
        motivo = lineas[i].trim();
        break;
      }
    }
    final existe = !veredicto.contains('NO existe');
    final tabla = lineas.sublist(0, idx).join('\n').trim();

    if (modo == Modo.limite && existe) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _recuadroLimite(context, _texLimite(veredicto)),
          if (motivo.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(motivo, style: TextStyle(color: cs.onSurfaceVariant)),
          ],
          const SizedBox(height: 16),
          Text(
            'Aproximación numérica',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          _tablaMono(tabla),
        ],
      );
    }

    final fondo = existe ? _Marcador.fondo(context) : cs.errorContainer;
    final color = existe ? _Marcador.texto(context) : cs.onErrorContainer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: fondo,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    existe ? Icons.check_circle_outline : Icons.cancel_outlined,
                    color: color,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      veredicto,
                      style: TextStyle(
                        fontFamily: _fuenteMath,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
              if (motivo.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(motivo, style: TextStyle(color: color)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          modo == Modo.limite ? 'Aproximación numérica' : 'Aproximación con h → 0',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        _tablaMono(tabla),
      ],
    );
  }

  Widget _tablaMono(String t) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Text(
        t,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.4),
      ),
    );
  }
}