import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/watch_presentation.dart';
import '../view_models/watch_details_view_model.dart';

/// Line chart of the last 60 days with a dashed median line and a dotted
/// target line (DESIGN.md Price chart). The canvas is hidden from screen
/// readers, which read [ChartData.summary] instead.
class PriceChart extends StatelessWidget {
  const PriceChart({super.key, required this.data});

  final ChartData data;

  static const height = 160.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = lookoutPalette(context);
    final caption = theme.textTheme.bodySmall!;
    final values = [
      for (final pt in data.points) pt.value,
      data.median,
      ?data.target,
    ];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final pad = math.max((high - low) * 0.15, 1.0);
    final latestColor = switch (data.latestTone) {
      StatusTone.good => p.chartPoint,
      StatusTone.info => p.info,
      StatusTone.attention => p.warning,
      StatusTone.neutral || StatusTone.plain => p.chartLine,
    };
    final last = data.points.length - 1;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Semantics(
      label: data.summary,
      image: true,
      child: ExcludeSemantics(
        child: Card.outlined(
          child: Padding(
            padding: const EdgeInsets.all(LookoutSpacing.md),
            child: SizedBox(
              height: height,
              child: LineChart(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 400),
                LineChartData(
                  minY: low - pad,
                  maxY: high + pad,
                  minX: data.points.first.day,
                  maxX: data.points.last.day,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: const FlTitlesData(show: false),
                  lineTouchData: const LineTouchData(enabled: false),
                  clipData: const FlClipData.all(),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (final pt in data.points) FlSpot(pt.day, pt.value),
                      ],
                      color: p.chartLine,
                      barWidth: 2,
                      isCurved: false,
                      belowBarData: BarAreaData(show: false),
                      dotData: FlDotData(
                        checkToShowDot: (spot, bar) =>
                            spot.x == data.points[last].day,
                        getDotPainter: (spot, percent, bar, index) =>
                            FlDotCirclePainter(
                              radius: 5,
                              color: latestColor,
                              strokeWidth: 0,
                              strokeColor: latestColor,
                            ),
                      ),
                    ),
                  ],
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      HorizontalLine(
                        y: data.median,
                        color: p.chartMedian,
                        strokeWidth: 1,
                        dashArray: const [6, 4],
                        label: HorizontalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          style: caption.copyWith(color: p.textSecondary),
                          labelResolver: (_) => data.medianLabel,
                        ),
                      ),
                      if (data.target != null)
                        HorizontalLine(
                          y: data.target!,
                          color: p.chartTarget,
                          strokeWidth: 1,
                          dashArray: const [4, 4],
                          label: HorizontalLineLabel(
                            show: true,
                            alignment: Alignment.bottomLeft,
                            style: caption.copyWith(color: p.chartTarget),
                            labelResolver: (_) => data.targetLabel!,
                          ),
                        ),
                    ],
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
