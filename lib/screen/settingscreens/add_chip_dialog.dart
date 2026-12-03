import 'package:material_ui/material_ui.dart';

// 직군·기업 추가 창: 빈 값이면 입력칸 아래에 안내, 최대 20자
// 취소하면 null, 추가하면 앞뒤 공백을 뺀 이름을 돌려줌
Future<String?> showAddChipDialog(BuildContext context, String title) {
  final controller = TextEditingController();
  String? error; // 입력칸 아래에 보여 줄 안내 (없으면 null)
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 20,
          decoration: InputDecoration(errorText: error),
          onChanged: (_) {
            // 다시 입력하기 시작하면 안내 지우기
            if (error != null) setDialogState(() => error = null);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty) {
                setDialogState(() => error = 'Please enter a name.');
                return;
              }
              Navigator.pop(dialogContext, text);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    ),
  );
}