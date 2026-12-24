import 'dart:io';

import 'package:aves/model/settings/enums/entry_background.dart';
import 'package:aves/widgets/desktop/macos_ui.dart';
import 'package:aves/widgets/common/basic/color_indicator.dart';
import 'package:aves/widgets/common/fx/checkered_decoration.dart';
import 'package:aves_model/aves_model.dart';
import 'package:material_ui/material_ui.dart';

class EntryBackgroundSelector extends StatefulWidget {
  final ValueGetter<EntryBackground> getter;
  final ValueSetter<EntryBackground> setter;

  const new({
    super.key,
    required this.getter,
    required this.setter,
  });

  @override
  State<EntryBackgroundSelector> createState() => _EntryBackgroundSelectorState();
}

class _EntryBackgroundSelectorState extends State<EntryBackgroundSelector> {
  @override
  Widget build(BuildContext context) {
    if (Platform.isMacOS) {
      final current = widget.getter();
      final palette = MacosPalette.of(context);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          EntryBackground.white,
          EntryBackground.black,
          EntryBackground.checkered,
        ].map((bg) {
          final selected = bg == current;
          return Padding(
            padding: const EdgeInsets.only(left: 8),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () {
                  widget.setter(bg);
                  setState(() {});
                },
                child: Container(
                  width: 32,
                  height: 32,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? palette.accent : palette.divider,
                      width: selected ? 2.2 : 1,
                    ),
                  ),
                  child: ClipOval(
                    child: bg == EntryBackground.checkered
                        ? CustomPaint(painter: CheckeredPainter(checkSize: 4))
                        : ColoredBox(color: bg.color),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      );
    }
    return DropdownButtonHideUnderline(
      child: DropdownButton<EntryBackground>(
        items: _buildItems(context),
        value: widget.getter(),
        onChanged: (selected) {
          if (selected != null) {
            widget.setter(selected);
            setState(() {});
          }
        },
      ),
    );
  }

  List<DropdownMenuItem<EntryBackground>> _buildItems(BuildContext context) {
    return [
      EntryBackground.white,
      EntryBackground.black,
      EntryBackground.checkered,
    ].map((selected) {
      return DropdownMenuItem<EntryBackground>(
        value: selected,
        child: ColorIndicator(
          value: selected.isColor ? selected.color : null,
          child: selected == EntryBackground.checkered
              ? ClipOval(
                  child: CustomPaint(
                    painter: CheckeredPainter(
                      checkSize: ColorIndicator.radius,
                    ),
                  ),
                )
              : null,
        ),
      );
    }).toList();
  }
}
