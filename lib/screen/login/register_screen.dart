import 'package:group_project/utils/block_overlay.dart';
import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/network.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  // TextField()에 적힌 값을 사용하기 위한 컨트롤러 생성
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password1 = TextEditingController();
  final TextEditingController _password2 = TextEditingController();

  String errorMessage = '';
  bool _isLoading = false;
  bool _obscurePassword1 = true;
  bool _obscurePassword2 = true;

  // 사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    clearTouchBlock(context);
    _name.dispose();
    _email.dispose();
    _password1.dispose();
    _password2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isLoading,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          scrolledUnderElevation: 0,
          leading: IconButton(
              onPressed: _isLoading ? null : () => Navigator.pop(context),
              icon: const Icon(
                Icons.arrow_back,
                size: 30,
              )),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            child: Container(
              padding: const EdgeInsets.only(bottom: 24),
              width: MediaQuery.of(context).size.width,
              alignment: Alignment.center,
              child: Column(
                children: [
                  const SizedBox(height: 14),
                  const Text(
                    'Prepi',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 50),
                  const Text(
                    'Create Account',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    'Enter your email to sign up for this app',
                    style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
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
                            controller: _name,
                            decoration: const InputDecoration(
                              hintText: 'Enter your name',
                              border: InputBorder.none,
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _name,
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
                            obscureText: _obscurePassword1,
                            controller: _password1,
                            decoration: const InputDecoration(
                              hintText: 'Password (6+ characters)',
                              border: InputBorder.none,
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword1 = !_obscurePassword1;
                            });
                          },
                          icon: Icon(
                            _obscurePassword1
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 20,
                            color: Colors.grey,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _password1,
                          builder: (context, value, _) {
                            final len = value.text.length;
                            return Text.rich(
                              TextSpan(
                                children: [
                                  if (len < 10)
                                    const TextSpan(
                                      text: '0',
                                      style: TextStyle(color: Colors.transparent),
                                    ),
                                  TextSpan(text: '$len/20'),
                                ],
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                fontFeatures: [FontFeature.tabularFigures()],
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
                            obscureText: _obscurePassword2,
                            controller: _password2,
                            decoration: const InputDecoration(
                              hintText: 'Confirm your password',
                              border: InputBorder.none,
                              counterText: '',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword2 = !_obscurePassword2;
                            });
                          },
                          icon: Icon(
                            _obscurePassword2
                                ? Icons.visibility_off
                                : Icons.visibility,
                            size: 20,
                            color: Colors.grey,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          visualDensity: VisualDensity.compact,
                        ),
                        const SizedBox(width: 6),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _password2,
                          builder: (context, value, _) {
                            final len = value.text.length;
                            return Text.rich(
                              TextSpan(
                                children: [
                                  if (len < 10)
                                    const TextSpan(
                                      text: '0',
                                      style: TextStyle(color: Colors.transparent),
                                    ),
                                  TextSpan(text: '$len/20'),
                                ],
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                fontFeatures: [FontFeature.tabularFigures()],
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
                  SizedBox(
                    width: 300,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _isLoading
                          ? null
                          : () async {
                              FocusScope.of(context).unfocus();
                              final String validationError = _inputCheck();
                              setState(() {
                                errorMessage = validationError;
                              });
                              // _inputCheck에서 오류가 없었다면 로그인창으로 넘어감
                              if (validationError == '') {
                                await _registerSuccess(context);
                              }
                            },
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

  // 회원가입 기입 텍스트 검사 함수
  String _inputCheck() {
    String email = _email.text;
    String password1 = _password1.text;
    String password2 = _password2.text;
    String name = _name.text.trim();

    // AI 코드 활용
    // ^[^@\s] : @와 공백을 제외한 문자가 1자 이상 필수
    // @ : @ 기호 필수
    // [a-zA-Z0-9-]+ : @ 직후 영문/숫자/하이픈 1자 이상 필수
    // \. : . 기호 필수
    // [a-zA-Z]{2,} : 확장자 2자 이상 필수
    final RegExp emailCheck =
        RegExp(r'^[^@\s]+@[a-zA-Z0-9-]+\.[a-zA-Z]{2,}(?:\.[a-zA-Z]{2,})?$');

    if (name.isEmpty) {
      return 'Please enter your name.';
    }
    if (email.isEmpty) {
      return 'Please enter your email.';
    }
    if (email.contains(' ')) {
      return 'Email cannot contain spaces.';
    }
    if (!emailCheck.hasMatch(email)) {
      return 'Please enter a valid email (e.g., email@domain.com).';
    }
    if (password1.isEmpty || password2.isEmpty) {
      return 'Please enter your password.';
    }
    if (password1.contains(' ') || password2.contains(' ')) {
      return 'Password cannot contain spaces.';
    }
    if (password1.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    if (password1 != password2) {
      return 'Passwords do not match.';
    }
    return '';
  }

  // 회원가입 완료 하면 작동할 함수
  Future<void> _registerSuccess(BuildContext context) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      errorMessage = '';
    });
    touchBlock(context, true);

    bool registered = false;

    try {
      final bool isAdded = await UserManager.add(
        UserData(
          id: _email.text.trim().toLowerCase(), // 이메일은 대소문자 구분 안하기로 통일
          password: _password1.text,
          name: _name.text.trim(),
        ),
      );

      if (!mounted) return;

      if (!isAdded) {
        setState(() {
          errorMessage = 'This email is already registered.';
        });
        return;
      }
      registered = true;
    } on NetworkException catch (e) {
      if (!mounted) return;

      setState(() {
        errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = 'Registration failed. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() {
          clearTouchBlock(context);
          _isLoading = false;
        });
      }
    }
    if (registered && context.mounted) {
      Navigator.pop(context);
    }
  }
}
