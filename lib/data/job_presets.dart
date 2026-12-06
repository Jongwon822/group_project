import 'package:material_ui/material_ui.dart' show IconData, Icons;

//버튼으로 보여줄 영어 기본 직무 목록
const List<String> humanitiesJobPresets = [
  'Business & Strategy',
  'Marketing',
  'Sales',
  'HR',
  'Finance & Accounting',
  'PR & Advertising',
  'Education',
];

const List<String> scienceJobPresets = [
  'Software',
  'Data Analytics',
  'AI',
  'Semiconductors',
  'Electronics & IT',
  'Mechanical Engineering',
  'Biotech',
];

//영어 직무 이름으로 아이콘 선택
IconData resumeJobIcon(String? job) {
  const icons = <String, IconData>{
    'Business & Strategy': Icons.assignment_outlined,
    'Marketing': Icons.track_changes_outlined,
    'Sales': Icons.handshake_outlined,
    'HR': Icons.groups_outlined,
    'Finance & Accounting': Icons.calculate_outlined,
    'PR & Advertising': Icons.campaign_outlined,
    'Education': Icons.school_outlined,
    'Software': Icons.computer_outlined,
    'Data Analytics': Icons.bar_chart_outlined,
    'AI': Icons.auto_awesome_outlined,
    'Semiconductors': Icons.memory_outlined,
    'Electronics & IT': Icons.sensors_outlined,
    'Mechanical Engineering': Icons.precision_manufacturing_outlined,
    'Biotech': Icons.biotech_outlined,
  };

  return icons[jobDisplayName(job)] ?? Icons.description_outlined;
}

//기존 저장 직군 영어 변환
String? jobDisplayName(String? job) {
  final name = job?.trim();
  if (name == null || name.isEmpty) return null;

  const labels = <String, String>{
    '경영·기획': 'Business & Strategy',
    '마케팅': 'Marketing',
    '영업': 'Sales',
    '인사': 'HR',
    '재무·회계': 'Finance & Accounting',
    '홍보·광고': 'PR & Advertising',
    '교육': 'Education',
    '소프트웨어': 'Software',
    '데이터 분석': 'Data Analytics',
    '반도체': 'Semiconductors',
    '전자정보': 'Electronics & IT',
    '기계': 'Mechanical Engineering',
    '바이오': 'Biotech',
  };

  return labels[name] ?? name;
}