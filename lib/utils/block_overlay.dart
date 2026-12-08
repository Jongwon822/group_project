import 'package:material_ui/material_ui.dart';

// 화면 별 잠금 관리
final Map<BuildContext, OverlayEntry> _blockEntries = {};

void touchBlock(BuildContext context, bool isLoading) {
  if (isLoading) {
    if (_blockEntries.containsKey(context) || !context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final entry = OverlayEntry(
      builder: (overlayContext) {
        final topExclusion =
            MediaQuery.paddingOf(overlayContext).top + kToolbarHeight;
        const leftExclusion = kToolbarHeight;

        return Stack(
          children: [
            // 1. AppBar 영역 중 좌측 leading 버튼을 제외한 타이틀, 우측 actions 차단
            Positioned(
              top: 0,
              left: leftExclusion,
              right: 0,
              height: topExclusion,
              child: const ModalBarrier(
                dismissible: false,
                color: Colors.transparent,
              ),
            ),
            // 2. AppBar 아래 본문 및 하단 영역 전체 차단
            Positioned(
              top: topExclusion,
              left: 0,
              right: 0,
              bottom: 0,
              child: const ModalBarrier(
                dismissible: false,
                color: Colors.transparent,
              ),
            ),
          ],
        );
      },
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
    }
    return;
  }

  final entry = _blockEntries.remove(context);
  if (entry != null) {
    entry.remove();
  }
}

// AI 사용 코드, 다이어로그 떴을 때 화면 클리 가능하게 허용
Future<bool> showCancelAiLoadingDialog(
    BuildContext context, {
      String title = 'Cancel AI Loading',
      String content =
      'AI recommendation is currently in progress.\nDo you want to leave to the previous screen and cancel it?',
      String stayText = 'Stay',
      String leaveText = 'Leave',
      Color leaveColor = const Color(0xFFDC2626),
      void Function(BuildContext? dialogContext)? onDialogContextChanged,
    }) async {
  if (_blockEntries.containsKey(context)) {
    clearTouchBlock(context);
  }

  bool? confirmed;
  try {
    confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        onDialogContextChanged?.call(dialogContext);
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
            content: Text(
              content,
              style: const TextStyle(
                fontSize: 14,
                height: 1.5,
                color: Colors.black87,
              ),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(
                  stayText,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  leaveText,
                  style: TextStyle(
                    color: leaveColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  } finally {
    onDialogContextChanged?.call(null);
  }

  return confirmed == true;
}