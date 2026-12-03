// lib/widgets/scroll_edge_fades.dart
import 'package:material_ui/material_ui.dart';

/// Градиентные затемнения у краёв прокручиваемого содержимого.
/// Затемнение появляется только с той стороны, где за экраном
/// есть ещё контент — так видно, что список можно скроллить дальше.
class ScrollEdgeFades extends StatefulWidget {
  final Widget child;
  final Color color;
  final double fadeWidth;

  const ScrollEdgeFades({
    super.key,
    required this.child,
    required this.color,
    this.fadeWidth = 24,
  });

  @override
  State<ScrollEdgeFades> createState() => _ScrollEdgeFadesState();
}

class _ScrollEdgeFadesState extends State<ScrollEdgeFades> {
  bool _moreLeft = false;
  bool _moreRight = false;

  void _update(ScrollMetrics metrics) {
    final moreLeft = metrics.pixels > metrics.minScrollExtent + 0.5;
    final moreRight = metrics.pixels < metrics.maxScrollExtent - 0.5;
    if (moreLeft != _moreLeft || moreRight != _moreRight) {
      setState(() {
        _moreLeft = moreLeft;
        _moreRight = moreRight;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<Notification>(
      onNotification: (notification) {
        if (notification is ScrollNotification) {
          _update(notification.metrics);
        } else if (notification is ScrollMetricsNotification) {
          _update(notification.metrics);
        }
        return false;
      },
      child: Stack(
        children: [
          widget.child,
          if (_moreLeft)
            Positioned(
              key: const Key('edge_fade_left'),
              left: 0,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  width: widget.fadeWidth,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        widget.color,
                        widget.color.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_moreRight)
            Positioned(
              key: const Key('edge_fade_right'),
              right: 0,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(
                  width: widget.fadeWidth,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerRight,
                      end: Alignment.centerLeft,
                      colors: [
                        widget.color,
                        widget.color.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}