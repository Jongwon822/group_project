import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/screen/login/register_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:group_project/screen/login/id_password_finder_screen.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';
import 'package:group_project/data/job_recommendation.dart';

class LoginScreen extends StatefulWidget {
  final ValueChanged<String> login;

  const LoginScreen({super.key, required this.login});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // TextField()에 적힌 값을 사용하기 위한 컨트롤러 생성
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool autoLogin = false;
  String errorMessage = '';
  bool _isLoading = false;
  bool _obscurePassword = true;

  // 사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    clearTouchBlock(context);
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isLoading,
      child: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.only(bottom: 24),
              width: MediaQuery.of(context).size.width,
              alignment: Alignment.center,
              child: Column(
                children: [
                  const SizedBox(height: 70),
                  const Text(
                    'Prepi',
                    style: TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Login',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(height: 50),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    width: 300,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            maxLength: 30,
                            controller: _email,
                            decoration: const InputDecoration(
                              hintText: 'Enter your email',
                              border: InputBorder.none,
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _email,
                          builder: (context, value, _) {
                            return Text(
                              '${value.text.length}/30',
                              style: const TextStyle(
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    width: 300,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            maxLength: 20,
                            obscureText: _obscurePassword,
                            controller: _password,
                            decoration: const InputDecoration(
                              hintText: 'Enter your password',
                              border: InputBorder.none,
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 20,
                            color: Colors.grey,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6,),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _password,
                          builder: (context, value, _) {
                            return Text(
                              '${value.text.length}/20',
                              style: const TextStyle(
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    width: 354,
                    child: Row(
                      children: [
                        Checkbox(
                          value: autoLogin,
                          onChanged: (value) {
                            setState(() {
                              autoLogin = value!;
                            });
                          },
                        ),
                        const Text('Keep me signed in')
                      ],
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  SizedBox(
                    width: 300,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _onLoginPressed,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Text(
                              'Continue',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(
                    height: 10,
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Spacer(),
                            TextButton(
                              onPressed: () {
                                // 비밀번호 찾기 창 => 이메일, 이름을 입력하면 출력해줌
                                _openIdPasswordFinder('id');
                              },
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: EdgeInsets.zero,
                              ),
                              child: const Text(
                                "Forgot email?",
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        height: 13,
                        width: 1,
                        color: Colors.grey,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      TextButton(
                        onPressed: () {
                          // 비밀번호 찾기 창 => 이메일, 이름을 입력하면 출력해줌
                          _openIdPasswordFinder('password');
                        },
                        style: TextButton.styleFrom(
                          minimumSize: Size.zero,
                          padding: EdgeInsets.zero,
                        ),
                        child: const Text(
                          "Forgot password?",
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Container(
                        height: 13,
                        width: 1,
                        color: Colors.grey,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      Expanded(
                        child: Row(
                          children: [
                            TextButton(
                              onPressed: () {
                                _openRegister();
                              },
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: EdgeInsets.zero,
                              ),
                              child: const Text(
                                "Register",
                                style: TextStyle(
                                  color: Color(0xFF4F46E5),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const Spacer(),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(
                    height: 20,
                  ),
                  SizedBox(
                    child: Text(
                      errorMessage,
                      style: const TextStyle(color: Colors.red),
                    ),
                  )
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 회원가입 창 넘어갔다가 다시 돌아올 때 에러 메세지랑 입력 내용 지우는 함수
  Future<void> _openRegister() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const RegisterScreen(),
      ),
    );
    if (mounted) {
      setState(() {
        errorMessage = '';
        _email.clear();
        _password.clear();
        _obscurePassword = true;
      });
    }
  }

  // 비밀번호 찾기 창 넘어갔다가 다시 돌아올 때 에러 메세지랑 입력 내용 지우는 함수
  Future<void> _openIdPasswordFinder(String selection) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PasswordFinderScreen(selection: selection),
      ),
    );
    if (mounted) {
      setState(() {
        errorMessage = '';
        _email.clear();
        _password.clear();
      });
    }
  }

  Future<void> _onLoginPressed() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim().toLowerCase();
    final password = _password.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() {
        errorMessage = 'Please enter your email and password.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      errorMessage = '';
    });
    touchBlock(context, true);

    String result = '';
    try {
      result = await _loginCheck(email, password);
      if (result.isEmpty) {
        final user = UserManager.uds.firstWhere((u) => u.id == email);
        if (await UserManager.activateSessionForUser(user)) {
          await _savedAutoLogin(autoLogin, email);
          try {
            await JobRecommendationService.pruneStaleRecommendedJobs(user);
          } catch (_) {}
        } else {
          result = 'Failed to connect to server. Please try again.';
        }
      }
    } catch (_) {
      result = 'Failed to connect to server. Please try again.';
    } finally {
      if (mounted) {
        clearTouchBlock(context);
        setState(() {
          _isLoading = false;
          errorMessage = result;
        });
      }
    }

    if (!mounted) return;
    if (result.isEmpty) widget.login(email);
  }

// [수정] 매개변수 String email 추가 및 _email.text 대신 trim된 email 저장
  Future<void> _savedAutoLogin(bool autoLogin, String email) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (autoLogin) {
      await prefs.setString('id', email); // [수정] _email.text -> email
      await prefs.setBool('autoLogin', true);
    } else {
      await prefs.setBool('autoLogin', false);
      await prefs.remove('id');
    }
  }

// [수정] UserManager.load() 대신 UserManager.fetchUser(email) 호출 및 NetworkException 처리
  Future<String> _loginCheck(String email, String password) async {
    if (email.isEmpty || password.isEmpty) {
      return 'Please enter your email and password.';
    }

    UserData? ud;
    try {
      ud = await UserManager.fetchUser(email);
    } on NetworkException catch (e) {
      return e.message;
    } catch (_) {
      return 'Failed to connect to server. Please try again.';
    }

    if (ud == null) return 'No account found with this email.';
    if (ud.password != password) return 'Incorrect password.';
    return '';
  }
}
