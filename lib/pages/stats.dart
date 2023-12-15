/*
 * @file stats.dart
 * @author Sciroccogti (scirocco_gti@yeah.net)
 * @brief 
 * @date 2022-08-10 21:53:00
 * @modified: 2022-08-10 21:53:12
 */
//import 'package:fl_chart_app/presentation/resources/app_resources.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:money_tracker/vars.dart';
import 'package:money_tracker/pages/home.dart';
import 'package:syncfusion_flutter_charts/charts.dart';
import 'dart:math';
import 'dart:core';

class StatsPage extends StatefulWidget {
  StatsPage({Key? key}) : super(key: key);

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int lCnt = 0, pCnt = 0;
  ChartType cType = ChartType.line;
  LineChartType lcType = LineChartType.pdf;
  BillType bType = BillType.income;
  List<double> preAsset = [0.0, 0.0];

  @override
  Widget build(BuildContext context) {
    String titleTxt = "";
    if (cType == ChartType.line) {
      titleTxt = lcType == LineChartType.pdf ? "本周期各时段统计量" : "本周期累积统计量";
    } else if (cType == ChartType.pie) {
      titleTxt = bType == BillType.income ? "本周期收入条目占比" : "本周期支出条目占比";
    }

    List<_ChartData> chartWeeklyData =
        getLineChartSpot(preAsset, testDataIn, testDataOut, lcType);

    return Scaffold(
      //child: Text("统计数据 $cnt"),
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          titleTxt,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis, // 显示不完，就在后面显示..
          style: TextStyle(
            fontSize: 20.0, // 文字大小
            color: primaryColor, // 文字颜色
          ),
        ),
      ),
      body: ListView(
        //mainAxisSize: MainAxisSize.min,
        //mainAxisAlignment: MainAxisAlignment.center, //spaceEvenly
        children: [
          //getWeeklyLineChart(preAsset, testDataIn, testDataOut, lcType),
          getDefaultLineChartSub(chartWeeklyData, true),
          Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly, //spaceEvenly
              children: [
                ElevatedButton(
                  child: const Icon(Icons.query_stats),
                  onPressed: () {
                    setState(() {
                      cType = ChartType.line;
                      lCnt++;
                      lcType =
                          lCnt % 2 == 1 ? LineChartType.pdf : LineChartType.cdf;
                    });
                    if (kDebugMode) {
                      print(lCnt);
                    }
                  },
                ),
                ElevatedButton(
                  child: const Icon(Icons.pie_chart),
                  onPressed: () {
                    setState(() {
                      cType = ChartType.pie;
                      pCnt++;
                      bType = pCnt % 2 == 1 ? BillType.income : BillType.outlay;
                    });
                    if (kDebugMode) {
                      print(pCnt);
                    }
                  },
                ),
              ]),
        ],
      ),

      /*floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.query_stats),
        onPressed: () {
          setState(() {
            lCnt++;
            lcType = lCnt % 2 == 1 ? LineChartType.pdf : LineChartType.cdf;
          });
          if (kDebugMode) {
            print(lCnt);
          }
        },
      ),*/
    );
  }
}

LineChart getWeeklyLineChart(double pre, List<double> dataIn,
    List<double> dataOut, LineChartType lcType) {
  List<Color> gradientColors = [
    AppColors.contentColorCyan,
    AppColors.contentColorBlue,
  ];

  List<double> plotData = getPeriodSavingData(pre, dataIn, dataOut, lcType);
  double minDimY =
      plotData.reduce(min) - figScaleFactor * plotData.reduce(min).abs();
  double maxDimY =
      plotData.reduce(max) + figScaleFactor * plotData.reduce(max).abs();

  return LineChart(
    LineChartData(
      gridData: FlGridData(
        show: true,
        drawVerticalLine: true,
        horizontalInterval: 1,
        verticalInterval: 1,
        getDrawingHorizontalLine: (value) {
          return const FlLine(
            color: AppColors.mainGridLineColor,
            strokeWidth: 1,
          );
        },
        getDrawingVerticalLine: (value) {
          return const FlLine(
            color: AppColors.mainGridLineColor,
            strokeWidth: 1,
          );
        },
      ),
      titlesData: FlTitlesData(
        show: true,
        rightTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
        topTitles: const AxisTitles(
          sideTitles: SideTitles(showTitles: false),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 30,
            interval: 1,
            getTitlesWidget: bottomTitleWidgetsWeekly,
          ),
        ),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            interval: 1,
            getTitlesWidget: leftTitleWidgetsWeekly,
            reservedSize: 42,
          ),
        ),
      ),
      borderData: FlBorderData(
        show: true,
        border: Border.all(color: const Color(0xff37434d)),
      ),
      minX: 1,
      maxX: 7,
      minY: minDimY, // 0
      maxY: maxDimY, // 200
      lineBarsData: [
        LineChartBarData(
          spots: getPeriodSavingSpot(pre, dataIn, dataOut, lcType),
          isCurved: true,
          gradient: LinearGradient(
            colors: gradientColors,
          ),
          barWidth: 5,
          isStrokeCapRound: true,
          dotData: const FlDotData(
            show: false,
          ),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              colors: gradientColors
                  .map((color) => color.withOpacity(0.3))
                  .toList(),
            ),
          ),
        ),
        // read about it in the LineChartData section
      ],
    ),
    duration: const Duration(milliseconds: 150), // Optional
    curve: Curves.linear, // Optional
  );
}

List<FlSpot> getPeriodSavingSpot(double pre, List<double> dataIn,
    List<double> dataOut, LineChartType lcType) {
  int n = dataIn.length;
  List<FlSpot> spotList = [];
  if (dataOut.length != n) return spotList;
  if (lcType == LineChartType.pdf) {
    for (int i = 0; i < n; i++) {
      spotList.add(FlSpot(i + 1, dataIn[i] - dataOut[i]));
    }
  } else if (lcType == LineChartType.cdf) {
    double sum = pre;
    for (int i = 0; i < n; i++) {
      sum += (dataIn[i] - dataOut[i]);
      spotList.add(FlSpot(i + 1, sum));
    }
  }
  return spotList;
}

List<double> getPeriodSavingData(double pre, List<double> dataIn,
    List<double> dataOut, LineChartType lcType) {
  int n = dataIn.length;
  List<double> dataList = [];
  if (dataOut.length != n) return dataList;
  if (lcType == LineChartType.pdf) {
    for (int i = 0; i < n; i++) {
      dataList.add(dataIn[i] - dataOut[i]);
    }
  } else if (lcType == LineChartType.cdf) {
    double sum = pre;
    for (int i = 0; i < n; i++) {
      sum += (dataIn[i] - dataOut[i]);
      dataList.add(sum);
    }
  }
  return dataList;
}

Widget buttonSection = Row(
  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
  children: [
    _buildButtonColumn(primaryColor, Icons.call, 'CALL'),
    _buildButtonColumn(primaryColor, Icons.near_me, 'ROUTE'),
    _buildButtonColumn(primaryColor, Icons.share, 'SHARE'),
  ],
);

Column _buildButtonColumn(Color color, IconData icon, String label) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, color: color),
      Container(
        margin: const EdgeInsets.only(top: 8),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: color,
          ),
        ),
      ),
    ],
  );
}

Widget bottomTitleWidgetsWeekly(double value, TitleMeta meta) {
  const style = TextStyle(
    fontWeight: FontWeight.bold,
    fontSize: 12,
  );
  Widget text;
  switch (value.toInt()) {
    case 1:
      text = const Text('一', style: style);
      break;
    case 2:
      text = const Text('二', style: style);
      break;
    case 3:
      text = const Text('三', style: style);
      break;
    case 4:
      text = const Text('四', style: style);
      break;
    case 5:
      text = const Text('五', style: style);
      break;
    case 6:
      text = const Text('六', style: style);
      break;
    case 7:
      text = const Text('日', style: style);
      break;
    default:
      text = const Text('', style: style);
      break;
  }

  return SideTitleWidget(
    axisSide: meta.axisSide,
    child: text,
  );
}

Widget bottomTitleWidgetsYearly(double value, TitleMeta meta) {
  const style = TextStyle(
    fontWeight: FontWeight.bold,
    fontSize: 16,
  );
  Widget text;
  switch (value.toInt()) {
    case 1:
      text = const Text('一', style: style);
      break;
    case 2:
      text = const Text('二', style: style);
      break;
    case 3:
      text = const Text('三', style: style);
      break;
    case 4:
      text = const Text('四', style: style);
      break;
    case 5:
      text = const Text('五', style: style);
      break;
    case 6:
      text = const Text('六', style: style);
      break;
    case 7:
      text = const Text('七', style: style);
      break;
    case 8:
      text = const Text('八', style: style);
      break;
    case 9:
      text = const Text('九', style: style);
      break;
    case 10:
      text = const Text('十', style: style);
      break;
    case 11:
      text = const Text('十一', style: style);
      break;
    case 12:
      text = const Text('十二', style: style);
      break;
    default:
      text = const Text('', style: style);
      break;
  }

  return SideTitleWidget(
    axisSide: meta.axisSide,
    child: text,
  );
}

Widget leftTitleWidgetsWeekly(double value, TitleMeta meta) {
  const style = TextStyle(
    fontWeight: FontWeight.bold,
    fontSize: 15,
  );
  String text;
  switch (value.toInt()) {
    case 1:
      text = '1';
      break;
    case 5:
      text = '5';
      break;
    case 10:
      text = '10';
      break;
    case 15:
      text = '15';
      break;
    case 30:
      text = '30';
      break;
    case 50:
      text = '50';
      break;
    case 100:
      text = '100';
      break;
    case 200:
      text = '200';
      break;
    case 500:
      text = '500';
      break;
    default:
      return Container();
  }

  return Text(text, style: style, textAlign: TextAlign.left);
}

Widget leftTitleWidgetsYearly(double value, TitleMeta meta) {
  const style = TextStyle(
    fontWeight: FontWeight.bold,
    fontSize: 15,
  );
  String text;
  switch (value.toInt()) {
    case 1000:
      text = '1000';
      break;
    case 5000:
      text = '5000';
      break;
    case 10000:
      text = '10000';
      break;
    case 50000:
      text = '50000';
      break;
    default:
      return Container();
  }

  return Text(text, style: style, textAlign: TextAlign.left);
}

SfCartesianChart getDefaultLineChartSub(
    List<_ChartData> chartData, bool isTileView) {
  return SfCartesianChart(
    plotAreaBorderWidth: 0,
    //title: ChartTitle(text: '收支情况统计'),
    legend: Legend(
        isVisible: isTileView ? false : true,
        overflowMode: LegendItemOverflowMode.wrap),
    primaryXAxis: NumericAxis(
        edgeLabelPlacement: EdgeLabelPlacement.shift,
        interval: 5,
        majorGridLines: const MajorGridLines(width: 0)),
    primaryYAxis: NumericAxis(
        labelFormat: '{value}',
        axisLine: const AxisLine(width: 0),
        majorTickLines: const MajorTickLines(color: Colors.transparent)),
    series: getLineSeries(chartData, isTileView),
    tooltipBehavior: TooltipBehavior(enable: true),
  );
}

List<_ChartData> getLineChartSpot(List<double> pre, List<double> dataIn,
    List<double> dataOut, LineChartType lcType) {
  int n = dataIn.length;
  List<_ChartData> spotList = [];
  if (dataOut.length != n) return spotList;
  if (lcType == LineChartType.pdf) {
    for (int i = 0; i < n; i++) {
      spotList.add(_ChartData(i + 1, dataIn[i], dataOut[i]));
    }
  } else if (lcType == LineChartType.cdf) {
    double sum1 = pre[0], sum2 = pre[1];
    for (int i = 0; i < n; i++) {
      sum1 += dataIn[i];
      sum2 += dataOut[i];
      spotList.add(_ChartData(i + 1, sum1, sum2));
    }
  }
  return spotList;
}

List<LineSeries<_ChartData, num>> getLineSeries(
    List<_ChartData> chartData, bool isTileView) {
  /*final List<_ChartData> chartData = <_ChartData>[
    _ChartData(2005, testDataIn[0], 28),
    _ChartData(2006, 24, 44),
    _ChartData(2007, 36, 48),
    _ChartData(2008, 38, 50),
    _ChartData(2009, 54, 66),
    _ChartData(2010, 57, 78),
    _ChartData(2011, 70, 84),
    _ChartData(2012, 50, 60),
    _ChartData(2013, 88, 70),
    _ChartData(2014, 60, 40),
    _ChartData(2015, 80, 60),
    _ChartData(2016, 40, 50),
    _ChartData(2017, 20, 10),
    _ChartData(2018, 90, 100),
    _ChartData(2019, 30, 50),
  ];*/
  return <LineSeries<_ChartData, num>>[
    LineSeries<_ChartData, num>(
        animationDuration: 2500,
        enableTooltip: true,
        dataSource: chartData,
        xValueMapper: (_ChartData sales, _) => sales.x,
        yValueMapper: (_ChartData sales, _) => sales.y,
        width: 2,
        name: '收入',
        markerSettings: const MarkerSettings(isVisible: true)),
    LineSeries<_ChartData, num>(
        animationDuration: 2500,
        enableTooltip: true,
        dataSource: chartData,
        width: 2,
        name: '支出',
        xValueMapper: (_ChartData sales, _) => sales.x,
        yValueMapper: (_ChartData sales, _) => sales.y2,
        markerSettings: const MarkerSettings(isVisible: true)),
  ];
}

class _ChartData {
  _ChartData(this.x, this.y, this.y2);
  final num x;
  final num y;
  final num y2;
}
