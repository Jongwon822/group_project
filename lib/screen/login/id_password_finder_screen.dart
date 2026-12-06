import 'package:material_ui/material_ui.dart';
import 'package:group_project/data/user_data.dart';
import 'package:group_project/data/network.dart';
import 'package:group_project/utils/block_overlay.dart';

class PasswordFinderScreen extends StatefulWidget {
  final String selection;

  const PasswordFinderScreen({super.key, required this.selection});

  @override
  State<PasswordFinderScreen> createState() => _PasswordFinderScreenState();
}

class _PasswordFinderScreenState extends State<PasswordFinderScreen> {
  // TextField()에 적힌 값을 사용하기 위한 컨트롤러 생성
  final TextEditingController _text1 = TextEditingController();
  final TextEditingController _text2 = TextEditingController();

  String errorMessage = '';
  String output = '';
  bool findCheck = false;
  bool _isLoading = false;
  bool _obscurePassword = true;

  // 사용이 끝난 컨트롤러는 dispose()
  @override
  void dispose() {
    clearTouchBlock(context);
    _text1.dispose();
    _text2.dispose();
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
                  findCheck == false
                      ? widget.selection == 'id'
                          ? _finder(
                              'Find Email',
                              'Enter your information to find your email',
                              'Enter your password')
                          : _finder(
                              'Find Password',
                              'Enter your information to find your password',
                              'Enter your email')
                      : widget.selection == 'id'
                          ? _output('Find Email', output)
                          : _output(
                              'Find Password',
                              _maskPassword(output),
                              note:
                                  'For your security, only the first 2 characters are shown.',
                            )
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 비밀번호는 앞 2글자만 보여 주고 나머지는 *로 가림 (예: ab******)
  String _maskPassword(String pw) {
    if (pw.length <= 2) return '*' * pw.length;
    return pw.substring(0, 2) + '*' * (pw.length - 2);
  }

  // note: 결과 상자 아래에 작게 보여 줄 안내 (없으면 생략)
  Widget _output(String title, String output, {String? note}) {
    return Column(children: [
      Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 34),
      Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          height: 100,
          width: 300,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey),
          ),
          alignment: Alignment.center,
          child: Text(
            output,
            style: const TextStyle(fontSize: 18),
          )),
      if (note != null) ...[
        const SizedBox(height: 12),
        Text(
          note,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.grey),
        ),
      ],
    ]);
  }

  // text1 = name, text2 = email or password 로 사용
  Widget _finder(String title, String subTitle, String hintText) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        Text(
          subTitle,
          style: const TextStyle(
              fontSize: 14, color: Colors.grey, fontWeight: FontWeight.bold),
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
                  controller: _text1,
                  decoration: const InputDecoration(
                    hintText: 'Enter your name',
                    border: InputBorder.none,
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text1,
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
                  maxLength: widget.selection == 'id' ? 20 : 30,
                  obscureText:
                      widget.selection == 'id' ? _obscurePassword : false,
                  controller: _text2,
                  decoration: InputDecoration(
                    hintText: hintText,
                    border: InputBorder.none,
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (widget.selection == 'id') ...{
                IconButton(
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                    size: 20,
                    color: Colors.grey,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(
                  width: 6,
                )
              },
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _text2,
                builder: (context, value, _) {
                  final len = value.text.length;
                  return widget.selection == 'id'
                      ? Text.rich(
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
                        )
                      : Text(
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
        const SizedBox(
          height: 10,
        ),
        SizedBox(
          width: 300,
          height: 48,
          child: ElevatedButton(
            onPressed: _isLoading ? null : _onFindPressed,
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
                    'Find',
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
    );
  }

  Future<String?> _isUserExits(
      String text1, String text2, String target) async {
    await UserManager.load();
    if (target == 'id') {
      UserData? ud = UserManager.uds
          .where((ud) => ud.name == text1 && ud.password == text2)
          .firstOrNull;
      if (ud != null) {
        return ud.id;
      } else {
        return null;
      }
    } else {
      UserData? ud = UserManager.uds
          .where((ud) => ud.name == text1 && ud.id == text2)
          .firstOrNull;
      if (ud != null) {
        return ud.password;
      } else {
        return null;
      }
    }
  }

  Future<void> _onFindPressed() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isLoading = true;
      errorMessage = '';
    });
    touchBlock(context, true);

    try {
      String? userOutput = await _isUserExits(
        _text1.text.trim(),
        _text2.text.trim(),
        widget.selection,
      );
      if (!mounted) return;

      if (userOutput == null) {
        setState(() {
          errorMessage = 'No matching account found.';
        });
      } else {
        setState(() {
          output = userOutput;
          findCheck = true;
        });
      }
    } on NetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errorMessage = 'Failed to connect to server. Please try again.';
      });
    } finally {
      if (mounted) {
        clearTouchBlock(context);
        setState(() => _isLoading = false);
      }
    }
  }
}
