import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/utils/glass_dashboard_theme.dart';
import '/utils/glass_theme.dart';
import 'table_pagination.dart';

const _headerStyle = TextStyle(
  fontSize: 10,
  fontWeight: FontWeight.w700,
  color: AppColors.slateLight,
  letterSpacing: 0.7,
);

const _glassHeaderStyle = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w700,
  color: GlassColors.textMuted,
  letterSpacing: 0.8,
);

/// Hairline between columns: visible enough to guide the eye across a wide
/// row, light enough not to read as a grid.
final _columnDivider = BorderSide(
  color: AppColors.border.withValues(alpha: 0.7),
);

/// Zebra striping plus hover for a table's rows. A row that already carries
/// its own colour (e.g. a selection) keeps it. Hover only shows on rows that
/// are interactive (DataRow.onSelectChanged / a tappable cell), which is how
/// DataTable reports it.
List<DataRow> stripeRows(List<DataRow> rows, {bool glass = false}) {
  return [
    for (var i = 0; i < rows.length; i++)
      DataRow(
        key: rows[i].key,
        selected: rows[i].selected,
        onSelectChanged: rows[i].onSelectChanged,
        onLongPress: rows[i].onLongPress,
        color: rows[i].color ??
            WidgetStateProperty.resolveWith((states) {
              if (glass) {
                // Translucent, so the glass panel behind still shows through.
                if (states.contains(WidgetState.selected)) {
                  return GlassColors.lighterRed.withValues(alpha: 0.4);
                }
                if (states.contains(WidgetState.hovered)) {
                  return Colors.white.withValues(alpha: 0.75);
                }
                return i.isOdd ? Colors.white.withValues(alpha: 0.32) : null;
              }
              if (states.contains(WidgetState.selected)) {
                return AppColors.activeBg;
              }
              if (states.contains(WidgetState.hovered)) {
                return AppColors.rowHover;
              }
              return i.isOdd ? AppColors.rowStripe : null;
            }),
        cells: rows[i].cells,
      ),
  ];
}

/// A column header in the dispatcher tables' style: small, upper-case, grey.
DataColumn tableColumn(String label) =>
    DataColumn(label: Text(label.toUpperCase()));

/// [DataTable] dressed like the dispatcher dashboard's tables: small
/// upper-case grey headers on white, thin [AppColors.border] row dividers and
/// 13px body text. Drop-in replacement; same columns/rows API.
///
/// It also handles its own sizing, so callers must NOT wrap it in a
/// horizontal [SingleChildScrollView]:
///  * wider than the window  -> it scrolls sideways (with a scrollbar);
///  * narrower than the window -> the columns share the spare width, so the
///    table always fills its card instead of leaving an empty margin.
class StyledDataTable extends StatelessWidget {
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final bool showCheckboxColumn;

  const StyledDataTable({
    super.key,
    required this.columns,
    required this.rows,
    this.showCheckboxColumn = true,
  });

  @override
  Widget build(BuildContext context) {
    final glass = isGlass(context);

    return Theme(
      data: Theme.of(context).copyWith(
        dividerColor: glass ? GlassColors.cardBorder : AppColors.border,
        hoverColor: glass
            ? GlassColors.themeRed.withValues(alpha: 0.04)
            : AppColors.brandWith(0.04),
      ),
      // Scrollbar + horizontal SingleChildScrollView + controller, always
      // visible, shared with every other table (see HorizontalScrollArea).
      // Its minimum width is the card's width, so DataTable's flexible
      // columns share any spare room.
      child: HorizontalScrollArea(
        child: DataTable(
          showCheckboxColumn: showCheckboxColumn,
          columns: columns,
          rows: stripeRows(rows, glass: glass),
          border: TableBorder(
            verticalInside: glass
                ? BorderSide(
                    color: GlassColors.cardBorder.withValues(alpha: 0.5),
                  )
                : _columnDivider,
          ),
          headingRowColor: WidgetStatePropertyAll(
            glass ? const Color(0xB3E6E6E6) : AppColors.tableHeaderBg,
          ),
          headingRowHeight: 38,
          dataRowMinHeight: 40,
          dataRowMaxHeight: 48,
          headingTextStyle: glass ? _glassHeaderStyle : _headerStyle,
          dataTextStyle: TextStyle(
            fontSize: 13,
            color: glass ? GlassColors.textFull : AppColors.text1,
          ),
          dividerThickness: 1,
          horizontalMargin: 14,
          columnSpacing: 18,
        ),
      ),
    );
  }
}
