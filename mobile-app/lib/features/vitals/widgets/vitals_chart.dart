import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:hms_offline/data/database/app_database.dart';

class VitalsChart extends StatelessWidget {
  final List<VitalSign> vitals;

  const VitalsChart({super.key, required this.vitals});

  @override
  Widget build(BuildContext context) {
    if (vitals.isEmpty) {
      return const SizedBox.shrink();
    }

    final sorted = [...vitals]
      ..sort((a, b) => a.measurementTime.compareTo(b.measurementTime));

    final hrSpots = <FlSpot>[];
    final o2Spots = <FlSpot>[];

    for (var i = 0; i < sorted.length; i++) {
      final x = i.toDouble();
      if (sorted[i].heartRate != null) {
        hrSpots.add(FlSpot(x, sorted[i].heartRate!.toDouble()));
      }
      if (sorted[i].oxygenSaturation != null) {
        o2Spots.add(FlSpot(x, sorted[i].oxygenSaturation!.toDouble()));
      }
    }

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: true),
        titlesData: const FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 32),
          ),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        lineBarsData: [
          if (hrSpots.isNotEmpty)
            LineChartBarData(
              spots: hrSpots,
              isCurved: true,
              color: Colors.red,
              barWidth: 2,
              dotData: const FlDotData(show: false),
            ),
          if (o2Spots.isNotEmpty)
            LineChartBarData(
              spots: o2Spots,
              isCurved: true,
              color: Colors.blue,
              barWidth: 2,
              dotData: const FlDotData(show: false),
            ),
        ],
      ),
    );
  }
}