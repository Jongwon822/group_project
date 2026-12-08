import 'package:flutter/material.dart';

// 화면 별 잠금 관리
final Map<BuildContext, OverlayEntry> _blockEntries = {};

void touchBlock(BuildContext context, bool isLoading) {
  if (isLoading) {
    if (_blockEntries.containsKey(context) || !context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (_) => const ModalBarrier(
        dismissible: false,
        color: Colors.transparent,
      ),
    );
    _blockEntries[context] = entry;
    overlay.insert(entry);
  } else {
    clearTouchBlock(context);
  }
}

void clearTouchBlock([BuildContext? context]) {
  if (context == null) {
    final entries = _blockEntries.values.toList();
    _blockEntries.clear();
    for (final entry in entries) {
      entry.remove();
      entry.dispose();
    }
    return;
  }

  final entry = _blockEntries.remove(context);
  if (entry != null) {
    entry.remove();
    entry.dispose();
  }
}