import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'screen_share/screen_share.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const EpicPenCloneApp());
}

class EpicPenCloneApp extends StatelessWidget {
  const EpicPenCloneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Epic Pen Clone',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00ADB5),
          secondary: Color(0xFF393E46),
          surface: Color(0xFF222831),
        ),
      ),
      home: const EpicPenHome(),
    );
  }
}

enum DrawType {
  cursor,
  pen,
  line,
  rect,
  circle,
  eraser,
}

class DrawElement {
  final DrawType type;
  final List<Offset> points;
  final Color color;
  final double strokeWidth;
  final bool isDashed;

  DrawElement({
    required this.type,
    required this.points,
    required this.color,
    required this.strokeWidth,
    this.isDashed = false,
  });
}

class EpicPenHome extends StatefulWidget {
  const EpicPenHome({super.key});

  @override
  State<EpicPenHome> createState() => _EpicPenHomeState();
}

class _EpicPenHomeState extends State<EpicPenHome> {
  static const MethodChannel _channel = MethodChannel('com.epicpenclone.overlay/window');

  // Window State
  Size screenSize = const Size(1920, 1080);
  double toolbarX = 100.0;
  double toolbarY = 100.0;
  final double toolbarWidth = 72.0;
  final double toolbarHeight = 490.0;
  
  // Drawing State
  DrawType activeTool = DrawType.cursor;
  Color activeColor = const Color(0xFFFF2E63); // Neon Red default
  double brushSize = 5.0;
  bool isDashed = false;
  bool isCanvasVisible = true;
  
  List<DrawElement> drawingElements = [];
  DrawElement? currentDrawingElement;

  // Web Specific State
  bool _isScreenSharing = false;

  // Color options
  final List<Color> colors = [
    const Color(0xFFFF2E63), // Neon Red
    const Color(0xFF08D9D6), // Cyan
    const Color(0xFFFFD460), // Yellow
    const Color(0xFFF08A5D), // Orange
    const Color(0xFFB83B5E), // Purple
    Colors.white,
    const Color(0xFF252A34), // Dark Grey
  ];
  
  bool _isColorTrayExpanded = false;

  // Brush sizes cycle
  final List<double> brushSizes = [2.0, 5.0, 10.0, 15.0, 25.0];

  @override
  void initState() {
    super.initState();
    _initWindow();
  }

  Future<void> _initWindow() async {
    if (kIsWeb) {
      // Set initial toolbar position on Web
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final size = MediaQuery.of(context).size;
        setState(() {
          toolbarX = size.width - toolbarWidth - 30;
          toolbarY = 100.0;
        });
      });
      return;
    }

    try {
      // Query screen size from macOS runner
      final Map<dynamic, dynamic>? size = await _channel.invokeMethod('getScreenSize');
      if (size != null) {
        final w = (size['width'] as num).toDouble();
        final h = (size['height'] as num).toDouble();
        
        setState(() {
          screenSize = Size(w, h);
          toolbarX = w - toolbarWidth - 40;
          toolbarY = 150.0;
        });
      }
      
      // Ensure always on top and set initial small layout
      await _channel.invokeMethod('setAlwaysOnTop', {'alwaysOnTop': true});
      await _updateWindowLayout();
    } catch (e) {
      debugPrint("Failed to initialize native window: $e");
    }
  }

  Future<void> _updateWindowLayout() async {
    if (kIsWeb) return;

    try {
      final bool isShrunk = activeTool == DrawType.cursor || !isCanvasVisible;
      
      if (isShrunk) {
        // Set window to toolbar size
        await _channel.invokeMethod('setWindowRect', {
          'x': toolbarX,
          'y': toolbarY,
          'width': toolbarWidth,
          'height': toolbarHeight,
        });
      } else {
        // Set window to full screen size
        await _channel.invokeMethod('setWindowRect', {
          'x': 0.0,
          'y': 0.0,
          'width': screenSize.width,
          'height': screenSize.height,
        });
      }
    } catch (e) {
      debugPrint("Failed to set window layout: $e");
    }
  }

  Size get effectiveScreenSize {
    if (kIsWeb) {
      return MediaQuery.of(context).size;
    }
    return screenSize;
  }

  // Handle toolbar drag
  void _onToolbarDrag(DragUpdateDetails details) {
    final newX = toolbarX + details.delta.dx;
    final newY = toolbarY + details.delta.dy;
    
    final size = effectiveScreenSize;
    
        // Clamp to screen boundaries
    final clampedX = newX.clamp(0.0, max(0.0, size.width - toolbarWidth)).toDouble();
    final clampedY = newY.clamp(0.0, max(0.0, size.height - toolbarHeight)).toDouble();

    setState(() {
      toolbarX = clampedX;
      toolbarY = clampedY;
    });

    // If shrunk, we must move the OS window in real-time
    final bool isShrunk = !kIsWeb && (activeTool == DrawType.cursor || !isCanvasVisible);
    if (isShrunk) {
      _channel.invokeMethod('setWindowRect', {
        'x': toolbarX,
        'y': toolbarY,
        'width': toolbarWidth,
        'height': toolbarHeight,
      });
    }
  }

  // Canvas gestures
  void _onPanStart(DragStartDetails details) {
    if (activeTool == DrawType.cursor || !isCanvasVisible) return;

    setState(() {
      currentDrawingElement = DrawElement(
        type: activeTool,
        points: [details.localPosition],
        color: activeColor,
        strokeWidth: brushSize,
        isDashed: isDashed,
      );
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (currentDrawingElement == null) return;

    setState(() {
      final points = List<Offset>.from(currentDrawingElement!.points);
      if (currentDrawingElement!.type == DrawType.pen || currentDrawingElement!.type == DrawType.eraser) {
        points.add(details.localPosition);
      } else {
        if (points.length < 2) {
          points.add(details.localPosition);
        } else {
          points[1] = details.localPosition;
        }
      }

      currentDrawingElement = DrawElement(
        type: currentDrawingElement!.type,
        points: points,
        color: currentDrawingElement!.color,
        strokeWidth: currentDrawingElement!.strokeWidth,
        isDashed: currentDrawingElement!.isDashed,
      );
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (currentDrawingElement == null) return;

    setState(() {
      drawingElements.add(currentDrawingElement!);
      currentDrawingElement = null;
    });
  }

  void _cycleBrushSize() {
    final currentIndex = brushSizes.indexOf(brushSize);
    final nextIndex = (currentIndex + 1) % brushSizes.length;
    setState(() {
      brushSize = brushSizes[nextIndex];
    });
  }

  void _selectTool(DrawType tool) async {
    setState(() {
      activeTool = tool;
      // If we select a drawing tool, make sure canvas is visible
      if (tool != DrawType.cursor) {
        isCanvasVisible = true;
      }
    });
    await _updateWindowLayout();
  }

  void _toggleVisibility() async {
    setState(() {
      isCanvasVisible = !isCanvasVisible;
    });
    await _updateWindowLayout();
  }

  void _clearCanvas() {
    setState(() {
      drawingElements.clear();
      currentDrawingElement = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Shrunk state (only on native) when tool is cursor or canvas is hidden
    final bool isShrunk = !kIsWeb && (activeTool == DrawType.cursor || !isCanvasVisible);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Web screen share background
          if (kIsWeb && _isScreenSharing)
            Positioned.fill(
              child: createScreenShareWidget(
                onStatusChanged: (active) {
                  setState(() {
                    _isScreenSharing = active;
                  });
                },
                onStop: () {
                  setState(() {
                    _isScreenSharing = false;
                  });
                },
              ),
            ),
            
          // 2. Main Drawing Canvas (fullscreen)
          if (!isShrunk)
            Positioned.fill(
              child: GestureDetector(
                onPanStart: _onPanStart,
                onPanUpdate: _onPanUpdate,
                onPanEnd: _onPanEnd,
                child: CustomPaint(
                  painter: CanvasPainter(
                    elements: drawingElements,
                    currentElement: currentDrawingElement,
                    isVisible: isCanvasVisible,
                  ),
                  child: Container(color: Colors.transparent),
                ),
              ),
            ),
            
          // 3. Floating Toolbar
          if (isShrunk)
            Positioned.fill(
              child: _buildToolbar(context, isShrunk: true),
            )
          else
            Positioned(
              left: toolbarX,
              top: toolbarY,
              width: toolbarWidth,
              height: toolbarHeight,
              child: _buildToolbar(context, isShrunk: false),
            ),
        ],
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, {required bool isShrunk}) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E2022).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 16,
            spreadRadius: 2,
            offset: const Offset(0, 4),
          ),
          if (activeTool != DrawType.cursor)
            BoxShadow(
              color: activeColor.withValues(alpha: 0.15),
              blurRadius: 12,
              spreadRadius: 1,
            ),
        ],
      ),
      child: Column(
        children: [
          // Drag handle
          GestureDetector(
            onPanUpdate: _onToolbarDrag,
            child: Container(
              height: 36,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(21)),
              ),
              child: Icon(
                Icons.drag_handle,
                color: Colors.white.withValues(alpha: 0.5),
                size: 20,
              ),
            ),
          ),
          
          Expanded(
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Column(
                  children: [
                    // Visibility Eye
                    _ToolbarButton(
                      icon: isCanvasVisible ? Icons.visibility : Icons.visibility_off,
                      tooltip: 'Toggle Visibility',
                      isActive: false,
                      color: isCanvasVisible ? const Color(0xFF00ADB5) : Colors.grey,
                      onTap: _toggleVisibility,
                    ),
                    const _Divider(),

                    // Cursor (Interact mode)
                    _ToolbarButton(
                      icon: Icons.mouse,
                      tooltip: 'Cursor (Interact)',
                      isActive: activeTool == DrawType.cursor,
                      onTap: () => _selectTool(DrawType.cursor),
                    ),

                    // Pen (Freehand)
                    _ToolbarButton(
                      icon: Icons.edit,
                      tooltip: 'Pen Tool',
                      isActive: activeTool == DrawType.pen,
                      onTap: () => _selectTool(DrawType.pen),
                    ),

                    // Line
                    _ToolbarButton(
                      icon: Icons.trending_flat,
                      tooltip: 'Line Tool',
                      isActive: activeTool == DrawType.line,
                      onTap: () => _selectTool(DrawType.line),
                    ),

                    // Rect
                    _ToolbarButton(
                      icon: Icons.crop_square,
                      tooltip: 'Rectangle Tool',
                      isActive: activeTool == DrawType.rect,
                      onTap: () => _selectTool(DrawType.rect),
                    ),

                    // Circle
                    _ToolbarButton(
                      icon: Icons.radio_button_unchecked,
                      tooltip: 'Circle Tool',
                      isActive: activeTool == DrawType.circle,
                      onTap: () => _selectTool(DrawType.circle),
                    ),

                    // Solid/Dashed Line toggle
                    _ToolbarButton(
                      icon: Icons.texture,
                      tooltip: isDashed ? 'Dashed Line Active' : 'Solid Line Active',
                      isActive: isDashed,
                      color: isDashed ? const Color(0xFF00ADB5) : Colors.white70,
                      onTap: () {
                        setState(() {
                          isDashed = !isDashed;
                        });
                      },
                    ),

                    // Eraser
                    _ToolbarButton(
                      icon: Icons.cleaning_services,
                      tooltip: 'Eraser',
                      isActive: activeTool == DrawType.eraser,
                      onTap: () => _selectTool(DrawType.eraser),
                    ),
                    const _Divider(),

                    // Brush Size indicator / cycle button
                    GestureDetector(
                      onTap: _cycleBrushSize,
                      child: Tooltip(
                        message: 'Brush Size: ${brushSize.toInt()}px',
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          child: Container(
                            width: max(4.0, min(24.0, brushSize)),
                            height: max(4.0, min(24.0, brushSize)),
                            decoration: BoxDecoration(
                              color: activeColor,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: activeColor.withValues(alpha: 0.4),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Collapsible Color Selector
                    _buildColorSelector(),
                    const _Divider(),

                    // Web Screen Share Button (Only visible on Web)
                    if (kIsWeb) ...[
                      _ToolbarButton(
                        icon: _isScreenSharing ? Icons.desktop_access_disabled : Icons.desktop_windows,
                        tooltip: _isScreenSharing ? 'Stop Screen Share' : 'Share Screen to Draw',
                        isActive: _isScreenSharing,
                        color: _isScreenSharing ? Colors.redAccent : const Color(0xFF00ADB5),
                        onTap: () {
                          if (_isScreenSharing) {
                            stopScreenShare(() {
                              setState(() {
                                _isScreenSharing = false;
                              });
                            });
                          } else {
                            startScreenShare((active) {
                              setState(() {
                                _isScreenSharing = active;
                              });
                            }, () {
                              setState(() {
                                _isScreenSharing = false;
                              });
                            });
                          }
                        },
                      ),
                      const _Divider(),
                    ],

                    // Trash (Clear canvas)
                    _ToolbarButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Clear Screen',
                      isActive: false,
                      color: Colors.redAccent,
                      onTap: _clearCanvas,
                    ),
                  ],
                ),
              ),
            ),
          ),
          
          // Exit button
          if (!kIsWeb)
            GestureDetector(
              onTap: () => SystemNavigator.pop(),
              child: Container(
                height: 36,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.08),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(21)),
                ),
                child: Icon(
                  Icons.power_settings_new,
                  color: Colors.redAccent.withValues(alpha: 0.7),
                  size: 18,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildColorSelector() {
    return Column(
      children: [
        GestureDetector(
          onTap: () {
            setState(() {
              _isColorTrayExpanded = !_isColorTrayExpanded;
            });
          },
          child: Container(
            width: 44,
            height: 40,
            alignment: Alignment.center,
            child: Icon(
              Icons.palette_outlined,
              color: activeColor,
              size: 24,
            ),
          ),
        ),
        if (_isColorTrayExpanded)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 4.0),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: colors.map((color) {
                final isSelected = color.toARGB32() == activeColor.toARGB32();
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      activeColor = color;
                      _isColorTrayExpanded = false;
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.transparent,
                          width: 1.5,
                        ),
                        boxShadow: [
                          if (isSelected)
                            BoxShadow(
                              color: color.withValues(alpha: 0.6),
                              blurRadius: 4,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }
}

class _ToolbarButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool isActive;
  final Color? color;
  final VoidCallback onTap;

  const _ToolbarButton({
    required this.icon,
    required this.tooltip,
    required this.isActive,
    this.color,
    required this.onTap,
  });

  @override
  State<_ToolbarButton> createState() => _ToolbarButtonState();
}

class _ToolbarButtonState extends State<_ToolbarButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final Color buttonColor = widget.isActive
        ? (widget.color ?? const Color(0xFF00ADB5))
        : (widget.color ?? Colors.white70);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedScale(
        scale: _isHovered ? 1.12 : 1.0,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOutBack,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Tooltip(
            message: widget.tooltip,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.onTap,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.isActive
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.transparent,
                    border: Border.all(
                      color: widget.isActive
                          ? (widget.color ?? const Color(0xFF00ADB5)).withValues(alpha: 0.4)
                          : Colors.transparent,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    widget.icon,
                    color: buttonColor,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 4.0),
      child: Container(
        height: 1,
        color: Colors.white.withValues(alpha: 0.08),
      ),
    );
  }
}

class CanvasPainter extends CustomPainter {
  final List<DrawElement> elements;
  final DrawElement? currentElement;
  final bool isVisible;

  CanvasPainter({
    required this.elements,
    this.currentElement,
    this.isVisible = true,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (!isVisible) return;

    // Use saveLayer to isolate the eraser BlendMode.clear operations
    canvas.saveLayer(Rect.fromLTWH(0, 0, size.width, size.height), Paint());

    for (final element in elements) {
      _drawElement(canvas, element);
    }

    if (currentElement != null) {
      _drawElement(canvas, currentElement!);
    }

    canvas.restore();
  }

  void _drawElement(Canvas canvas, DrawElement element) {
    final paint = Paint()
      ..color = element.color
      ..strokeWidth = element.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (element.type == DrawType.eraser) {
      paint.blendMode = BlendMode.clear;
      paint.strokeWidth = element.strokeWidth * 3; // Wider eraser area
    }

    switch (element.type) {
      case DrawType.pen:
      case DrawType.eraser:
        if (element.points.isEmpty) return;
        
        if (element.isDashed && element.type != DrawType.eraser) {
          for (int i = 0; i < element.points.length - 1; i++) {
            _drawDashedLine(canvas, element.points[i], element.points[i + 1], paint, 10, 8);
          }
        } else {
          final path = Path()..moveTo(element.points.first.dx, element.points.first.dy);
          for (int i = 1; i < element.points.length; i++) {
            path.lineTo(element.points[i].dx, element.points[i].dy);
          }
          canvas.drawPath(path, paint);
        }
        break;

      case DrawType.line:
        if (element.points.length < 2) return;
        if (element.isDashed) {
          _drawDashedLine(canvas, element.points[0], element.points[1], paint, 12, 10);
        } else {
          canvas.drawLine(element.points[0], element.points[1], paint);
        }
        break;

      case DrawType.rect:
        if (element.points.length < 2) return;
        final rect = Rect.fromPoints(element.points[0], element.points[1]);
        if (element.isDashed) {
          _drawDashedRect(canvas, rect, paint, 12, 10);
        } else {
          canvas.drawRect(rect, paint);
        }
        break;

      case DrawType.circle:
        if (element.points.length < 2) return;
        final center = element.points[0];
        final radius = (element.points[1] - center).distance;
        if (element.isDashed) {
          _drawDashedCircle(canvas, center, radius, paint, 12, 10);
        } else {
          canvas.drawCircle(center, radius, paint);
        }
        break;
      
      case DrawType.cursor:
        break;
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint, double dashWidth, double dashSpace) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final distance = sqrt(dx * dx + dy * dy);
    if (distance == 0) return;
    
    final double dashCount = (distance / (dashWidth + dashSpace)).floorToDouble();
    final double xStep = dx / distance;
    final double yStep = dy / distance;
    
    for (int i = 0; i < dashCount; i++) {
      final double startDist = i * (dashWidth + dashSpace);
      final double endDist = startDist + dashWidth;
      canvas.drawLine(
        Offset(p1.dx + startDist * xStep, p1.dy + startDist * yStep),
        Offset(p1.dx + endDist * xStep, p1.dy + endDist * yStep),
        paint,
      );
    }
    
    final double remainder = distance - (dashCount * (dashWidth + dashSpace));
    if (remainder > 0) {
      final double startDist = dashCount * (dashWidth + dashSpace);
      final double endDist = startDist + min(remainder, dashWidth);
      canvas.drawLine(
        Offset(p1.dx + startDist * xStep, p1.dy + startDist * yStep),
        Offset(p1.dx + endDist * xStep, p1.dy + endDist * yStep),
        paint,
      );
    }
  }

  void _drawDashedRect(Canvas canvas, Rect rect, Paint paint, double dashWidth, double dashSpace) {
    _drawDashedLine(canvas, rect.topLeft, rect.topRight, paint, dashWidth, dashSpace);
    _drawDashedLine(canvas, rect.topRight, rect.bottomRight, paint, dashWidth, dashSpace);
    _drawDashedLine(canvas, rect.bottomRight, rect.bottomLeft, paint, dashWidth, dashSpace);
    _drawDashedLine(canvas, rect.bottomLeft, rect.topLeft, paint, dashWidth, dashSpace);
  }

  void _drawDashedCircle(Canvas canvas, Offset center, double radius, Paint paint, double dashLength, double dashSpace) {
    if (radius <= 0) return;
    final double circumference = 2 * pi * radius;
    final int dashCount = max(4, (circumference / (dashLength + dashSpace)).floor());
    final double angleStep = 2 * pi / dashCount;
    final double dashAngle = (dashLength / circumference) * 2 * pi;
    
    for (int i = 0; i < dashCount; i++) {
      final double startAngle = i * angleStep;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        dashAngle,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CanvasPainter oldDelegate) {
    return oldDelegate.elements != elements ||
        oldDelegate.currentElement != currentElement ||
        oldDelegate.isVisible != isVisible;
  }
}
