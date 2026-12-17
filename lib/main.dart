// PocoyiPhone 0.1.0 — SOLO la pantalla de inicio, estilo iPhone.
// Orden de Linejaque 2026-12-17: «Hazte nomás la pantalla de inicio,
// a ver si lo haces bien». Apps reales del teléfono, dock de liquid
// glass con el material de Mornye (liquid_glass_widgets, el mismo
// paquete que PocoyiTUBE Music), Dynamic Island, Spotlight al
// deslizar hacia abajo y modo edición con jiggle al dejar picado.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const PocoyiPhoneApp());
}

class PocoyiPhoneApp extends StatelessWidget {
  const PocoyiPhoneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PocoyiPhone',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        fontFamily: 'Roboto',
      ),
      home: const HomeScreen(),
    );
  }
}

class AppInfo {
  const AppInfo({
    required this.label,
    required this.packageName,
    required this.className,
    required this.icon,
  });

  final String label;
  final String packageName;
  final String className;
  final Uint8List icon;
}

/// El vidrio de Mornye: material iOS 27 oscuro con el cuerpo
/// oscurecido (bodyShade 0.55) para que las etiquetas blancas se
/// lean sobre fondos claros, igual que en PocoyiTUBE Music.
Widget mornyeGlass({
  required double radius,
  required Widget child,
  bool premium = false,
}) {
  return AdaptiveGlass(
    quality: premium ? GlassQuality.premium : GlassQuality.standard,
    shape: LiquidRoundedRectangle(borderRadius: radius),
    settings: LiquidGlassSettings.ios27Dark.copyWith(bodyShade: 0.55),
    child: child,
  );
}

const _channel = MethodChannel('pocoyiphone/home');

class _Wallpaper {
  const _Wallpaper(this.base, this.blobs);
  final List<Color> base;
  final List<Color> blobs;
}

const _wallpapers = <_Wallpaper>[
  // Azul / morado, el clásico de iPhone.
  _Wallpaper(
    [Color(0xFF10215C), Color(0xFF050914)],
    [Color(0xFF2F6BFF), Color(0xFF7B4DFF), Color(0xFF00A8E8)],
  ),
  // Naranja / rosa atardecer.
  _Wallpaper(
    [Color(0xFF5B1B4D), Color(0xFF1D0B2E)],
    [Color(0xFFFF7A45), Color(0xFFFF3D7F), Color(0xFFFFC24B)],
  ),
  // Verde / teal.
  _Wallpaper(
    [Color(0xFF063B33), Color(0xFF041A24)],
    [Color(0xFF2EE6A8), Color(0xFF0EA5B7), Color(0xFF7ED957)],
  ),
  // Grafito, casi negro.
  _Wallpaper(
    [Color(0xFF232328), Color(0xFF0A0A0C)],
    [Color(0xFF5B6472), Color(0xFF2E3440), Color(0xFF8E9AAF)],
  ),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  List<AppInfo> _apps = const [];
  bool _loading = true;
  String? _error;
  Set<String> _hidden = {};
  int _wallpaper = 0;
  bool _isDefaultHome = true;

  final _pageController = PageController();
  int _page = 0;
  bool _editing = false;
  bool _spotlight = false;
  bool _islandOpen = false;
  Timer? _islandTimer;

  DateTime _now = DateTime.now();
  int _battery = -1;
  bool _charging = false;
  Timer? _clockTimer;
  int _ticks = 0;

  late final AnimationController _jiggle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 130),
  );

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrefs();
    _loadApps();
    _loadBattery();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _ticks++;
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      if (_ticks % 30 == 0) _loadBattery();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _islandTimer?.cancel();
    _jiggle.dispose();
    _pageController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      _checkDefaultHome();
      _loadBattery();
    }
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _hidden = (prefs.getStringList('hiddenApps') ?? const []).toSet();
      _wallpaper = prefs.getInt('wallpaper') ?? 0;
    });
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hiddenApps', _hidden.toList());
    await prefs.setInt('wallpaper', _wallpaper);
  }

  Future<void> _loadApps() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('getApps');
      final apps = <AppInfo>[];
      for (final entry in raw ?? const []) {
        final map = Map<dynamic, dynamic>.from(entry as Map);
        apps.add(AppInfo(
          label: map['label'] as String? ?? '',
          packageName: map['package'] as String? ?? '',
          className: map['class'] as String? ?? '',
          icon: map['icon'] as Uint8List,
        ));
      }
      if (!mounted) return;
      setState(() {
        _apps = apps;
        _loading = false;
        _error = null;
      });
      _checkDefaultHome();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'No pude leer tus apps: $e';
      });
    }
  }

  Future<void> _loadBattery() async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getBattery');
      if (!mounted || map == null) return;
      setState(() {
        _battery = (map['level'] as num?)?.toInt() ?? -1;
        _charging = map['charging'] as bool? ?? false;
      });
    } catch (_) {
      // La batería es decoración de la barra: si falla, no truena nada.
    }
  }

  Future<void> _checkDefaultHome() async {
    try {
      final value = await _channel.invokeMethod<bool>('isDefaultHome');
      if (!mounted) return;
      setState(() => _isDefaultHome = value ?? true);
    } catch (_) {}
  }

  Future<void> _launch(AppInfo app) async {
    HapticFeedback.lightImpact();
    try {
      await _channel.invokeMethod<bool>('launchApp', {
        'package': app.packageName,
        'class': app.className,
      });
    } catch (_) {}
  }

  /// Las 4 del dock, como en iPhone: Teléfono, navegador,
  /// mensajes/WhatsApp y Cámara. Si falta alguna, se rellena.
  List<AppInfo> get _dockApps {
    AppInfo? pick(List<String> packages, List<String> labels) {
      for (final app in _apps) {
        if (packages.contains(app.packageName)) return app;
      }
      for (final app in _apps) {
        final label = app.label.toLowerCase();
        if (labels.any(label.contains)) return app;
      }
      return null;
    }

    final chosen = <AppInfo>[];
    void add(AppInfo? app) {
      if (app != null && !chosen.contains(app)) chosen.add(app);
    }

    add(pick(
      ['com.google.android.dialer', 'com.samsung.android.dialer',
       'com.android.dialer'],
      ['teléfono', 'telefono', 'phone', 'llamadas'],
    ));
    add(pick(
      ['com.android.chrome', 'org.mozilla.firefox', 'com.brave.browser'],
      ['chrome', 'navegador', 'browser', 'safari'],
    ));
    add(pick(
      ['com.whatsapp', 'com.google.android.apps.messaging',
       'com.samsung.android.messaging'],
      ['whatsapp', 'mensajes', 'messages'],
    ));
    add(pick(
      ['com.android.camera2', 'com.google.android.GoogleCamera',
       'com.sec.android.app.camera', 'com.motorola.camera3'],
      ['cámara', 'camara', 'camera'],
    ));
    for (final app in _apps) {
      if (chosen.length >= 4) break;
      add(app);
    }
    return chosen.take(4).toList();
  }

  List<List<AppInfo>> get _pages {
    final dock = _dockApps.map((a) => a.packageName).toSet();
    final visible = _apps
        .where((a) => !_hidden.contains(a.packageName))
        .where((a) => !dock.contains(a.packageName))
        .toList();
    final pages = <List<AppInfo>>[];
    var index = 0;
    // Primera página: widgets + 16 apps. Las demás: 24.
    var capacity = 16;
    while (index < visible.length || pages.isEmpty) {
      final end = math.min(index + capacity, visible.length);
      pages.add(visible.sublist(index, end));
      index = end;
      capacity = 24;
      if (index >= visible.length) break;
    }
    return pages;
  }

  void _setEditing(bool value) {
    if (_editing == value) return;
    setState(() => _editing = value);
    if (value) {
      HapticFeedback.mediumImpact();
      _jiggle.repeat(reverse: true);
    } else {
      _jiggle.stop();
      _jiggle.value = 0;
    }
  }

  void _openSpotlight() {
    if (_spotlight || _editing) return;
    HapticFeedback.lightImpact();
    setState(() => _spotlight = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocus.requestFocus();
    });
  }

  void _closeSpotlight() {
    _searchFocus.unfocus();
    setState(() {
      _spotlight = false;
      _query = '';
      _searchController.clear();
    });
  }

  void _toggleIsland() {
    HapticFeedback.lightImpact();
    _islandTimer?.cancel();
    setState(() => _islandOpen = !_islandOpen);
    if (_islandOpen) {
      _islandTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _islandOpen = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (_spotlight) {
          _closeSpotlight();
        } else if (_editing) {
          _setEditing(false);
        } else if (_page != 0) {
          _pageController.animateToPage(
            0,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
          );
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            // Fondo tipo iPhone, con fundido al cambiarlo.
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 600),
                child: CustomPaint(
                  key: ValueKey(_wallpaper),
                  painter: _WallpaperPainter(
                      _wallpapers[_wallpaper % _wallpapers.length]),
                  size: Size.infinite,
                ),
              ),
            ),
            Column(
              children: [
                _StatusBar(now: _now, battery: _battery, charging: _charging),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CupertinoActivityIndicator(
                                  radius: 16, color: Colors.white),
                              SizedBox(height: 16),
                              Text(
                                'Obteniendo tus apps…',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                        )
                      : _error != null
                          ? _ErrorView(
                              message: _error!,
                              onRetry: () {
                                setState(() => _loading = true);
                                _loadApps();
                              },
                            )
                          : GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onVerticalDragEnd: (details) {
                                if ((details.primaryVelocity ?? 0) > 350) {
                                  _openSpotlight();
                                }
                              },
                              onLongPress: _showHomeMenu,
                              onTap: () {
                                if (_editing) _setEditing(false);
                              },
                              child: PageView.builder(
                                controller: _pageController,
                                itemCount: pages.length,
                                onPageChanged: (i) =>
                                    setState(() => _page = i),
                                itemBuilder: (context, index) => _HomePage(
                                  apps: pages[index],
                                  showWidgets: index == 0,
                                  now: _now,
                                  editing: _editing,
                                  jiggle: _jiggle,
                                  onLaunch: _launch,
                                  onLongPressApp: () => _setEditing(true),
                                  onHideApp: (app) {
                                    setState(
                                        () => _hidden.add(app.packageName));
                                    _savePrefs();
                                  },
                                ),
                              ),
                            ),
                ),
                _DotsAndSearch(pageCount: pages.length, page: _page),
                _Dock(
                  apps: _dockApps,
                  editing: _editing,
                  jiggle: _jiggle,
                  onLaunch: _launch,
                  onLongPressApp: () => _setEditing(true),
                ),
                const SizedBox(height: 26),
              ],
            ),
            // Dynamic Island, centrada sobre la barra de estado.
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: Center(child: _buildIsland()),
            ),
            // Botón «Listo» del modo edición, como en iOS.
            if (_editing)
              Positioned(
                top: 54,
                right: 20,
                child: GestureDetector(
                  onTap: () => _setEditing(false),
                  child: mornyeGlass(
                    radius: 999,
                    child: const Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      child: Text(
                        'Listo',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // Indicador de inicio, la barrita blanca de abajo.
            const Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: 134,
                  height: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                      boxShadow: [
                        BoxShadow(color: Colors.black38, blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_spotlight) _buildSpotlight(),
          ],
        ),
      ),
    );
  }

  Widget _buildIsland() {
    final open = _islandOpen;
    return GestureDetector(
      onTap: _toggleIsland,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutBack,
        width: open ? 330 : 118,
        height: open ? 86 : 32,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(open ? 42 : 999),
          boxShadow: const [
            BoxShadow(color: Colors.black45, blurRadius: 18, offset: Offset(0, 6)),
          ],
        ),
        child: open
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: Color(0xFF1C1C1E),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _charging
                            ? CupertinoIcons.battery_charging
                            : CupertinoIcons.battery_75_percent,
                        color: _charging
                            ? const Color(0xFF30D158)
                            : Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _battery >= 0 ? 'Batería $_battery%' : 'PocoyiPhone',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          _charging
                              ? 'Cargando'
                              : _longDate(_now),
                          style: const TextStyle(
                            color: Color(0xFF98989F),
                            fontSize: 13.5,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      _timeText(_now),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              )
            : const Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: EdgeInsets.only(right: 14),
                  child: SizedBox(
                    width: 10,
                    height: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFF1A2340),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildSpotlight() {
    final query = _query.trim().toLowerCase();
    final results = query.isEmpty
        ? _apps.take(8).toList()
        : _apps
            .where((a) => a.label.toLowerCase().contains(query))
            .take(24)
            .toList();
    return Positioned.fill(
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            color: Colors.black.withValues(alpha: 0.32),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: mornyeGlass(
                            radius: 999,
                            premium: true,
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocus,
                              onChanged: (v) => setState(() => _query = v),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                letterSpacing: -0.3,
                              ),
                              cursorColor: Colors.white,
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                hintText: 'Buscar',
                                hintStyle: TextStyle(
                                  color: Color(0xFFC7C7CC),
                                  fontSize: 17,
                                ),
                                prefixIcon: Icon(
                                  CupertinoIcons.search,
                                  color: Color(0xFFC7C7CC),
                                  size: 20,
                                ),
                                contentPadding:
                                    EdgeInsets.symmetric(vertical: 13),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        GestureDetector(
                          onTap: _closeSpotlight,
                          child: const Text(
                            'Cancelar',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      query.isEmpty ? 'Sugerencias' : 'Apps',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: results.isEmpty
                        ? const Center(
                            child: Text(
                              'Sin resultados',
                              style: TextStyle(
                                color: Color(0xFFC7C7CC),
                                fontSize: 16,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: results.length,
                            itemBuilder: (context, i) {
                              final app = results[i];
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  _closeSpotlight();
                                  _launch(app);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 7),
                                  child: Row(
                                    children: [
                                      _AppIconImage(app: app, size: 44),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          app.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 17,
                                            letterSpacing: -0.3,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showHomeMenu() {
    if (_editing || _spotlight) return;
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        Widget item(IconData icon, String text, VoidCallback action) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Navigator.of(sheetContext).pop();
              action();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              child: Row(
                children: [
                  Icon(icon, color: Colors.white, size: 22),
                  const SizedBox(width: 14),
                  Text(
                    text,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 30),
          child: mornyeGlass(
            radius: 30,
            premium: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item(CupertinoIcons.search, 'Buscar apps', _openSpotlight),
                const Divider(color: Color(0x33FFFFFF), height: 1, indent: 56),
                item(CupertinoIcons.photo_on_rectangle, 'Cambiar fondo', () {
                  setState(() =>
                      _wallpaper = (_wallpaper + 1) % _wallpapers.length);
                  _savePrefs();
                }),
                const Divider(color: Color(0x33FFFFFF), height: 1, indent: 56),
                item(CupertinoIcons.pencil, 'Editar pantalla de inicio',
                    () => _setEditing(true)),
                if (!_isDefaultHome) ...[
                  const Divider(
                      color: Color(0x33FFFFFF), height: 1, indent: 56),
                  item(CupertinoIcons.house_fill,
                      'Poner como pantalla de inicio', () {
                    _channel.invokeMethod<bool>('requestDefaultHome');
                  }),
                ],
                if (_hidden.isNotEmpty) ...[
                  const Divider(
                      color: Color(0x33FFFFFF), height: 1, indent: 56),
                  item(CupertinoIcons.eye, 'Mostrar apps ocultas', () {
                    setState(() => _hidden.clear());
                    _savePrefs();
                  }),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

String _timeText(DateTime now) {
  final hour = now.hour % 12 == 0 ? 12 : now.hour % 12;
  final minute = now.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

const _weekdays = [
  'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'
];
const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
  'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'
];

String _longDate(DateTime now) =>
    '${_weekdays[now.weekday - 1]} ${now.day} de ${_months[now.month - 1]}';

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.now,
    required this.battery,
    required this.charging,
  });

  final DateTime now;
  final int battery;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 14, 28, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _timeText(now),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                shadows: [Shadow(color: Colors.black38, blurRadius: 8)],
              ),
            ),
            const Spacer(),
            // Barras de señal, como las de iOS.
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 4; i++)
                  Container(
                    width: 3,
                    height: 4.0 + i * 2.2,
                    margin: const EdgeInsets.only(right: 1.6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 7),
            const Icon(CupertinoIcons.wifi, color: Colors.white, size: 17),
            const SizedBox(width: 7),
            if (battery >= 0)
              Text(
                '$battery',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                ),
              ),
            const SizedBox(width: 4),
            _BatteryIcon(level: battery, charging: charging),
          ],
        ),
      ),
    );
  }
}

class _BatteryIcon extends StatelessWidget {
  const _BatteryIcon({required this.level, required this.charging});
  final int level;
  final bool charging;

  @override
  Widget build(BuildContext context) {
    final fraction = level < 0 ? 0.75 : (level / 100).clamp(0.0, 1.0);
    final fill = charging
        ? const Color(0xFF30D158)
        : (level >= 0 && level <= 20
            ? const Color(0xFFFF453A)
            : Colors.white);
    return Row(
      children: [
        Container(
          width: 25,
          height: 12,
          padding: const EdgeInsets.all(1.6),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0x99FFFFFF), width: 1),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: fraction,
              child: Container(
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
        Container(
          width: 2.4,
          height: 5,
          margin: const EdgeInsets.only(left: 1),
          decoration: const BoxDecoration(
            color: Color(0x99FFFFFF),
            borderRadius: BorderRadius.horizontal(right: Radius.circular(2)),
          ),
        ),
      ],
    );
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage({
    required this.apps,
    required this.showWidgets,
    required this.now,
    required this.editing,
    required this.jiggle,
    required this.onLaunch,
    required this.onLongPressApp,
    required this.onHideApp,
  });

  final List<AppInfo> apps;
  final bool showWidgets;
  final DateTime now;
  final bool editing;
  final Animation<double> jiggle;
  final void Function(AppInfo) onLaunch;
  final VoidCallback onLongPressApp;
  final void Function(AppInfo) onHideApp;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final cellWidth = (width - 40) / 4;
    final iconSize = (cellWidth * 0.72).clamp(54.0, 62.0);
    final rows = showWidgets ? 4 : 6;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          const SizedBox(height: 8),
          if (showWidgets) ...[
            SizedBox(
              height: 150,
              child: Row(
                children: [
                  Expanded(child: _CalendarWidget(now: now)),
                  const SizedBox(width: 16),
                  Expanded(child: _ClockWidget(now: now)),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cellHeight = constraints.maxHeight / rows;
                return GridView.builder(
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 0,
                    crossAxisSpacing: 4,
                    childAspectRatio: cellWidth / cellHeight,
                  ),
                  itemCount: apps.length,
                  itemBuilder: (context, i) => _AppTile(
                    app: apps[i],
                    iconSize: iconSize,
                    index: i,
                    editing: editing,
                    jiggle: jiggle,
                    onLaunch: onLaunch,
                    onLongPress: onLongPressApp,
                    onHide: onHideApp,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CalendarWidget extends StatelessWidget {
  const _CalendarWidget({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, 8)),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _weekdays[now.weekday - 1].toUpperCase(),
            style: const TextStyle(
              color: Color(0xFFFF3B30),
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          Text(
            '${now.day}',
            style: const TextStyle(
              color: Colors.black,
              fontSize: 52,
              height: 1.05,
              fontWeight: FontWeight.w300,
              letterSpacing: -1.5,
            ),
          ),
          const Spacer(),
          Text(
            _months[now.month - 1],
            style: const TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClockWidget extends StatelessWidget {
  const _ClockWidget({required this.now});
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 20, offset: Offset(0, 8)),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: CustomPaint(
        painter: _ClockPainter(now, dark: false),
        size: Size.infinite,
      ),
    );
  }
}

class _ClockPainter extends CustomPainter {
  _ClockPainter(this.now, {this.dark = true});
  final DateTime now;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final tickPaint = Paint()
      ..color = dark ? Colors.white : Colors.black
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final angle = i * math.pi / 6;
      final outer = center +
          Offset(math.sin(angle), -math.cos(angle)) * radius;
      final inner = center +
          Offset(math.sin(angle), -math.cos(angle)) * (radius - 9);
      tickPaint.strokeWidth = i % 3 == 0 ? 3.4 : 2;
      canvas.drawLine(inner, outer, tickPaint);
    }
    void hand(double turns, double length, double width, Color color) {
      final angle = turns * 2 * math.pi;
      final end =
          center + Offset(math.sin(angle), -math.cos(angle)) * length;
      canvas.drawLine(
        center,
        end,
        Paint()
          ..color = color
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    final handColor = dark ? Colors.white : Colors.black;
    hand(((now.hour % 12) + now.minute / 60) / 12, radius * 0.52, 6,
        handColor);
    hand((now.minute + now.second / 60) / 60, radius * 0.78, 4.4,
        handColor);
    hand(now.second / 60, radius * 0.86, 2, const Color(0xFFFF9500));
    canvas.drawCircle(center, 4.5, Paint()..color = const Color(0xFFFF9500));
    canvas.drawCircle(center, 2, Paint()..color = dark ? Colors.black : Colors.white);
  }

  @override
  bool shouldRepaint(_ClockPainter old) =>
      old.now.second != now.second || old.dark != dark;
}

class _AppIconImage extends StatelessWidget {
  const _AppIconImage({required this.app, required this.size});
  final AppInfo app;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ios = _iosIcon(app, size);
    if (ios != null) return ios;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF111114),
        borderRadius: BorderRadius.circular(size * 0.225),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.225),
        child: Image.memory(
          app.icon,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
  }
}

class _AppTile extends StatefulWidget {
  const _AppTile({
    required this.app,
    required this.iconSize,
    required this.index,
    required this.editing,
    required this.jiggle,
    required this.onLaunch,
    required this.onLongPress,
    required this.onHide,
  });

  final AppInfo app;
  final double iconSize;
  final int index;
  final bool editing;
  final Animation<double> jiggle;
  final void Function(AppInfo) onLaunch;
  final VoidCallback onLongPress;
  final void Function(AppInfo) onHide;

  @override
  State<_AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<_AppTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tile = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedScale(
              scale: _pressed ? 0.88 : 1,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              child: _AppIconImage(app: widget.app, size: widget.iconSize),
            ),
            if (widget.editing)
              Positioned(
                top: -7,
                left: -7,
                child: GestureDetector(
                  onTap: () => widget.onHide(widget.app),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE5E5EA),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Colors.black26, blurRadius: 6),
                      ],
                    ),
                    child: const Icon(
                      CupertinoIcons.minus,
                      size: 15,
                      color: Color(0xFF3A3A3C),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          widget.app.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
            shadows: [Shadow(color: Colors.black54, blurRadius: 6)],
          ),
        ),
      ],
    );

    final content = widget.editing
        ? AnimatedBuilder(
            animation: widget.jiggle,
            builder: (context, child) {
              final phase = widget.index.isEven ? 1 : -1;
              final angle =
                  (widget.jiggle.value - 0.5) * 0.045 * phase;
              return Transform.rotate(angle: angle, child: child);
            },
            child: tile,
          )
        : tile;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        if (!widget.editing) widget.onLaunch(widget.app);
      },
      onLongPress: widget.onLongPress,
      child: content,
    );
  }
}

class _Dock extends StatelessWidget {
  const _Dock({
    required this.apps,
    required this.editing,
    required this.jiggle,
    required this.onLaunch,
    required this.onLongPressApp,
  });

  final List<AppInfo> apps;
  final bool editing;
  final Animation<double> jiggle;
  final void Function(AppInfo) onLaunch;
  final VoidCallback onLongPressApp;

  @override
  Widget build(BuildContext context) {
    if (apps.isEmpty) return const SizedBox(height: 96);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: mornyeGlass(
        radius: 32,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < apps.length; i++)
                _DockIcon(
                  app: apps[i],
                  index: i,
                  editing: editing,
                  jiggle: jiggle,
                  onLaunch: onLaunch,
                  onLongPress: onLongPressApp,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DockIcon extends StatefulWidget {
  const _DockIcon({
    required this.app,
    required this.index,
    required this.editing,
    required this.jiggle,
    required this.onLaunch,
    required this.onLongPress,
  });

  final AppInfo app;
  final int index;
  final bool editing;
  final Animation<double> jiggle;
  final void Function(AppInfo) onLaunch;
  final VoidCallback onLongPress;

  @override
  State<_DockIcon> createState() => _DockIconState();
}

class _DockIconState extends State<_DockIcon> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    Widget icon = AnimatedScale(
      scale: _pressed ? 0.86 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: _AppIconImage(app: widget.app, size: 58),
    );
    if (widget.editing) {
      icon = AnimatedBuilder(
        animation: widget.jiggle,
        builder: (context, child) => Transform.rotate(
          angle: (widget.jiggle.value - 0.5) *
              0.045 *
              (widget.index.isEven ? 1 : -1),
          child: child,
        ),
        child: icon,
      );
    }
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        if (!widget.editing) widget.onLaunch(widget.app);
      },
      onLongPress: widget.onLongPress,
      child: icon,
    );
  }
}

class _DotsAndSearch extends StatelessWidget {
  const _DotsAndSearch({required this.pageCount, required this.page});

  final int pageCount;
  final int page;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < pageCount; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 3.5),
              decoration: BoxDecoration(
                color: i == page
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.exclamationmark_triangle,
                color: Colors.white, size: 40),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: onRetry,
              child: mornyeGlass(
                radius: 999,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 22, vertical: 11),
                  child: Text(
                    'Reintentar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  _WallpaperPainter(this.wallpaper);
  final _Wallpaper wallpaper;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: wallpaper.base,
        ).createShader(rect),
    );
    final spots = <(Offset, double)>[
      (Offset(size.width * 0.85, size.height * 0.10), size.width * 0.85),
      (Offset(size.width * 0.05, size.height * 0.42), size.width * 0.95),
      (Offset(size.width * 0.80, size.height * 0.88), size.width * 0.90),
    ];
    for (var i = 0; i < spots.length; i++) {
      final (center, radius) = spots[i];
      final color = wallpaper.blobs[i % wallpaper.blobs.length];
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.55),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    // Velo inferior para que el dock y las etiquetas se lean.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.center,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.28),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_WallpaperPainter old) =>
      old.wallpaper != wallpaper;
}

/// Iconos estilo iOS dibujados para las apps del sistema: un iPhone
/// se reconoce por estos iconos, no por los de Android. Las apps de
/// terceros (WhatsApp, YouTube, TikTok…) conservan su icono real.
Widget? _iosIcon(AppInfo app, double size) {
  final pkg = app.packageName.toLowerCase();
  final label = app.label.toLowerCase();
  bool matches(List<String> pkgs, List<String> labels) =>
      pkgs.any(pkg.contains) || labels.any(label.contains);

  Widget tile(List<Color> colors, Widget child) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(size * 0.225),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.225),
        child: Center(child: child),
      ),
    );
  }

  Widget glyph(IconData icon, Color color, [double fraction = 0.52]) =>
      Icon(icon, color: color, size: size * fraction);

  if (matches(['dialer'], ['teléfono', 'telefono', 'phone'])) {
    return tile([const Color(0xFF67E05B), const Color(0xFF12C91E)],
        glyph(CupertinoIcons.phone_fill, Colors.white, 0.5));
  }
  if (matches(['chrome', 'firefox', 'brave', 'browser'],
      ['chrome', 'navegador', 'safari'])) {
    return tile([Colors.white, const Color(0xFFF2F2F7)],
        CustomPaint(size: Size.square(size * 0.78), painter: _SafariPainter()));
  }
  if (matches(['messaging', 'mms', 'sms'], ['mensajes', 'messages'])) {
    return tile([const Color(0xFF67E05B), const Color(0xFF12C91E)],
        glyph(CupertinoIcons.chat_bubble_fill, Colors.white, 0.56));
  }
  if (matches(['camera'], ['cámara', 'camara', 'camera'])) {
    return tile([const Color(0xFFF5F5F7), const Color(0xFFD9D9DE)],
        glyph(CupertinoIcons.camera_fill, const Color(0xFF3A3A3C), 0.58));
  }
  if (matches(['gallery', 'photos', 'sec.android.gallery'],
      ['galería', 'galeria', 'fotos', 'photos'])) {
    return tile([Colors.white, const Color(0xFFF2F2F7)],
        CustomPaint(size: Size.square(size * 0.72), painter: _PhotosPainter()));
  }
  if (matches(['deskclock', 'clock'], ['reloj', 'clock'])) {
    return tile([const Color(0xFF1C1C1E), Colors.black],
        Padding(
          padding: EdgeInsets.all(size * 0.1),
          child: CustomPaint(
              painter: _ClockPainter(DateTime.now()), size: Size.infinite),
        ));
  }
  if (matches(['settings'], ['ajustes', 'configuración', 'settings'])) {
    return tile([const Color(0xFFE8E8ED), const Color(0xFFC7C7CC)],
        glyph(CupertinoIcons.gear_alt_fill, const Color(0xFF48484A), 0.62));
  }
  if (matches(['gm', 'gmail', 'email', 'mail'], ['gmail', 'correo', 'mail'])) {
    return tile([const Color(0xFF3D9BFF), const Color(0xFF0A5CFF)],
        glyph(CupertinoIcons.envelope_fill, Colors.white, 0.58));
  }
  if (matches(['maps'], ['mapas', 'maps'])) {
    return tile([const Color(0xFFB8E986), const Color(0xFF7ED957)],
        glyph(CupertinoIcons.location_solid, const Color(0xFFFF3B30), 0.52));
  }
  if (matches(['vending', 'finsky'], ['play store'])) {
    return tile([const Color(0xFF19C2FB), const Color(0xFF1D62F0)],
        CustomPaint(size: Size.square(size * 0.6), painter: _AppStorePainter()));
  }
  if (matches(['calendar'], ['calendario', 'calendar'])) {
    final now = DateTime.now();
    return tile(
      [Colors.white, const Color(0xFFF2F2F7)],
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _weekdays[now.weekday - 1].substring(0, 3).toUpperCase(),
            style: TextStyle(
              color: const Color(0xFFFF3B30),
              fontSize: size * 0.17,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '${now.day}',
            style: TextStyle(
              color: Colors.black,
              fontSize: size * 0.42,
              height: 1,
              fontWeight: FontWeight.w300,
            ),
          ),
        ],
      ),
    );
  }
  if (matches(['calculator'], ['calculadora', 'calculator'])) {
    return tile([const Color(0xFF1C1C1E), Colors.black],
        glyph(CupertinoIcons.plus_slash_minus, const Color(0xFFFF9500), 0.54));
  }
  if (matches(['notes', 'memo'], ['notas', 'notes'])) {
    return tile(
      [Colors.white, const Color(0xFFF2F2F7)],
      Column(
        children: [
          Container(height: size * 0.3, color: const Color(0xFFFFD60A)),
          Expanded(
            child: Padding(
              padding: EdgeInsets.all(size * 0.14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(
                      height: size * 0.045,
                      decoration: BoxDecoration(
                        color: const Color(0xFFC7C7CC),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  if (matches(['weather'], ['clima', 'tiempo', 'weather'])) {
    return tile([const Color(0xFF3D7BFF), const Color(0xFF1D3FBF)],
        glyph(CupertinoIcons.cloud_sun_fill, Colors.white, 0.6));
  }
  if (matches(['documentsui', 'filemanager', 'myfiles'],
      ['archivos', 'mis archivos', 'files'])) {
    return tile([Colors.white, const Color(0xFFF2F2F7)],
        glyph(CupertinoIcons.folder_fill, const Color(0xFF0A84FF), 0.6));
  }
  if (matches(['contacts'], ['contactos', 'contacts'])) {
    return tile([const Color(0xFFB9BDC4), const Color(0xFF8E939B)],
        glyph(CupertinoIcons.person_fill, Colors.white, 0.62));
  }
  return null;
}

class _SafariPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF19C2FB), Color(0xFF1D62F0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    // Aguja de brújula: mitad roja, mitad blanca, en diagonal.
    final needle = Path()
      ..moveTo(center.dx + radius * 0.52, center.dy - radius * 0.52)
      ..lineTo(center.dx + radius * 0.14, center.dy + radius * 0.14)
      ..lineTo(center.dx - radius * 0.14, center.dy - radius * 0.14)
      ..close();
    canvas.drawPath(needle, Paint()..color = const Color(0xFFFF3B30));
    final tail = Path()
      ..moveTo(center.dx - radius * 0.52, center.dy + radius * 0.52)
      ..lineTo(center.dx + radius * 0.14, center.dy + radius * 0.14)
      ..lineTo(center.dx - radius * 0.14, center.dy - radius * 0.14)
      ..close();
    canvas.drawPath(tail, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SafariPainter old) => false;
}

class _PhotosPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const colors = [
      Color(0xFFFF9500), Color(0xFFFFCC00), Color(0xFF34C759),
      Color(0xFF00C7BE), Color(0xFF0A84FF), Color(0xFFBF5AF2),
      Color(0xFFFF375F), Color(0xFFFF6482),
    ];
    final center = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < colors.length; i++) {
      final angle = i * math.pi / 4;
      final petalCenter = center +
          Offset(math.cos(angle), math.sin(angle)) * size.width * 0.24;
      canvas.save();
      canvas.translate(petalCenter.dx, petalCenter.dy);
      canvas.rotate(angle + math.pi / 2);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * 0.3,
          height: size.width * 0.52,
        ),
        Paint()..color = colors[i].withValues(alpha: 0.75),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PhotosPainter old) => false;
}

class _AppStorePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = size.width * 0.13
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    canvas.drawLine(Offset(w * 0.5, h * 0.08), Offset(w * 0.14, h * 0.72), paint);
    canvas.drawLine(Offset(w * 0.5, h * 0.08), Offset(w * 0.86, h * 0.72), paint);
    canvas.drawLine(Offset(w * 0.08, h * 0.92), Offset(w * 0.92, h * 0.92), paint);
    canvas.drawLine(Offset(w * 0.3, h * 0.58), Offset(w * 0.7, h * 0.58), paint);
  }

  @override
  bool shouldRepaint(_AppStorePainter old) => false;
}
