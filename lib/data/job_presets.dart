import 'package:material_ui/material_ui.dart' show IconData, Icons;

// 버튼으로 보여줄 기본 직군 목록
const List<String> humanitiesJobPresets = [
  '경영·기획', '마케팅', '영업', '인사', '재무·회계', '홍보·광고', '교육',
];

const List<String> scienceJobPresets = [
  '소프트웨어', '데이터 분석', 'AI', '반도체', '전자정보', '기계', '바이오',
];

//직군에따라 다른 아이콘
IconData resumeJobIcon(String? job) {
  const icons = <String, IconData>{
    '경영·기획': Icons.assignment_outlined,
    '마케팅': Icons.track_changes_outlined,
    '영업': Icons.handshake_outlined,
    '인사': Icons.groups_outlined,
    '재무·회계': Icons.calculate_outlined,
    '홍보·광고': Icons.campaign_outlined,
    '교육': Icons.school_outlined,
    '소프트웨어': Icons.computer_outlined,
    '데이터 분석': Icons.bar_chart_outlined,
    'AI': Icons.auto_awesome_outlined,
    '반도체': Icons.memory_outlined,
    '전자정보': Icons.sensors_outlined,
    '기계': Icons.precision_manufacturing_outlined,
    '바이오': Icons.biotech_outlined,
  };

  return icons[job?.trim()] ?? Icons.description_outlined;
}