import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:zachranobed/common/presentation/utils/build_context_extensions.dart';
import 'package:zachranobed/common/presentation/widget/button/ui_button_size.dart';
import 'package:zachranobed/common/presentation/widget/button/ui_primary_button.dart';
import 'package:zachranobed/common/presentation/widget/card/ui_list_transparent_tile.dart';
import 'package:zachranobed/common/presentation/widget/form/ui_checkbox.dart';
import 'package:zachranobed/common/presentation/widget/layout/adaptive_content.dart';
import 'package:zachranobed/common/presentation/widget/overlay/ui_side_sheet.dart';
import 'package:zachranobed/features/food/presentation/model/food_allergen.dart';

/// A utility class for displaying a sheet that allows selecting
/// specific sub-categories of a [FoodAllergen].
///
/// In the web layout the selection opens in a side sheet. Otherwise it opens
/// in a bottom sheet.
///
/// Returns the updated list of selected allergen keys when saved:
/// - If all sub-items are selected, returns the parent allergen number (e.g. ["1"]).
/// - If some sub-items are selected, returns the specific sub-item keys (e.g. ["1a", "1b"]).
/// - If none are selected, returns an empty list.
class FoodAllergenSubSelectionSheet {
  FoodAllergenSubSelectionSheet._();

  /// Shows the sub-category selection sheet for [allergen].
  ///
  /// [currentSelection] is the full allergen selection list from the form.
  /// Returns the new allergen values for this group, or null if dismissed.
  static Future<List<String>?> show(
    BuildContext context, {
    required FoodAllergen allergen,
    required List<String> currentSelection,
  }) {
    if (AdaptiveContent.isWebLayout(context)) {
      return UiSideSheet.show<List<String>>(
        context,
        title: context.l10n.allergensList,
        builder: (context) => _SubSelectionContent(
          allergen: allergen,
          currentSelection: currentSelection,
          inSideSheet: true,
        ),
      );
    }

    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints.tightFor(width: 640.0),
      builder: (context) => _SubSelectionContent(
        allergen: allergen,
        currentSelection: currentSelection,
        inSideSheet: false,
      ),
    );
  }
}

class _SubSelectionContent extends StatefulWidget {
  final FoodAllergen allergen;
  final List<String> currentSelection;

  /// When true, the content is laid out for [UiSideSheet], which already
  /// shows the title. Otherwise it builds its own draggable bottom sheet.
  final bool inSideSheet;

  const _SubSelectionContent({
    required this.allergen,
    required this.currentSelection,
    required this.inSideSheet,
  });

  @override
  State<_SubSelectionContent> createState() => _SubSelectionContentState();
}

class _SubSelectionContentState extends State<_SubSelectionContent> {
  late List<bool> _subItemsChecked;

  @override
  void initState() {
    super.initState();
    _subItemsChecked = _initChecked();
  }

  List<bool> _initChecked() {
    final mainNumber = widget.allergen.number.toString();
    if (widget.currentSelection.contains(mainNumber)) {
      // All sub-items were previously selected as a group
      return List.filled(widget.allergen.subItems.length, true);
    }
    return widget.allergen.subItems
        .map((sub) => widget.currentSelection.contains(sub.key(widget.allergen.number)))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.inSideSheet) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 24.0,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _buildItems(context),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: _buildSaveButton(context),
          ),
        ],
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.0,
      maxChildSize: 0.9,
      snap: true,
      builder: (context, scrollController) {
        return Stack(
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                controller: scrollController,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 0.0, 16.0, 80.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.l10n.allergensList,
                        style: context.textStyles.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      ..._buildItems(context),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                color: context.uiColors.surfaceWhite,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: _buildSaveButton(context),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildItems(BuildContext context) {
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Container(
        width: double.infinity,
        height: 1.0,
        color: context.uiColors.inactive,
      ),
    );

    return [
      UiListTransparentTile(
        title: "${widget.allergen.number}. ${widget.allergen.text}",
        end: AbsorbPointer(
          child: UiCheckbox(
            isChecked: _areAllChecked(),
            onChanged: (_) {},
          ),
        ),
        onPressed: _toggleParent,
      ),
      ...widget.allergen.subItems.expandIndexed((index, subItem) {
        return [
          divider,
          UiListTransparentTile(
            title: "${subItem.key(widget.allergen.number)} ${subItem.text}",
            start: Icon(
              Icons.remove,
              size: 24,
              color: context.uiColors.textPrimary,
            ),
            end: AbsorbPointer(
              child: UiCheckbox(
                isChecked: _subItemsChecked[index],
                onChanged: (_) {},
              ),
            ),
            onPressed: () => _toggleSubItem(index),
          ),
        ];
      }),
    ];
  }

  Widget _buildSaveButton(BuildContext context) {
    return UiPrimaryButton(
      size: UiButtonSize.medium(fullWidth: true),
      text: context.l10n.allergensSave,
      onPressed: () => context.pop(_computeResult()),
    );
  }

  bool _areAllChecked() {
    return _subItemsChecked.every((c) => c);
  }

  void _toggleParent() {
    setState(() {
      final checkAll = !_areAllChecked();
      for (var i = 0; i < _subItemsChecked.length; i++) {
        _subItemsChecked[i] = checkAll;
      }
    });
  }

  void _toggleSubItem(int index) {
    setState(() {
      _subItemsChecked[index] = !_subItemsChecked[index];
    });
  }

  List<String> _computeResult() {
    if (_areAllChecked()) {
      return [widget.allergen.number.toString()];
    }
    return widget.allergen.subItems
        .whereIndexed((index, e) => _subItemsChecked[index])
        .map((e) => e.key(widget.allergen.number))
        .toList();
  }
}
