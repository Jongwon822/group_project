import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/screen/home_screen.dart';
import 'package:group_project/screen/settingscreens/settings_screen.dart';
import 'package:group_project/screen/calendar_screen.dart';
import 'package:group_project/screen/community_screen.dart';
// 로그인창 이외의 공간에서 계속 하단에 적용 될 BottomNavigationBar

class MainNavigationScreen extends StatefulWidget {

  final UserData ud;
  final VoidCallback logout;
  const MainNavigationScreen({super.key, required this.ud, required this.logout});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  // BottomNavigationBar로 보여줄 화면 리스트
  late final List<Widget> _pages = [
    HomeScreen(ud: widget.ud), // 분리한 상단 탭바 + 리스트뷰 화면
    CommunityScreen(ud: widget.ud),//커뮤니티 화면
    CalendarScreen(ud: widget.ud), // 달력 화면
    SettingScreen(ud: widget.ud, logout: widget.logout), // 임시 설정 화면 (로그아웃 기능만 대충 만들어둠) 디자인은 다시 해줄 것
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        backgroundColor: Colors.white,
        // bottomNavigationBar에서 label 표시 숨기기
        type: BottomNavigationBarType.fixed,
        showSelectedLabels: false,
        showUnselectedLabels: false,
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        selectedItemColor: Colors.black,
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'home'),
          BottomNavigationBarItem(icon: Icon(Icons.forum), label: 'community'),
          BottomNavigationBarItem(icon: Icon(Icons.calendar_month), label: 'calendar'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'setting'),
        ],
      ),
    );
  }
}