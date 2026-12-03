import 'package:flutter/material.dart';
import '../../core/widgets/capy_mascot.dart';
import '../../services/curriculum_generator_service.dart';
import '../../services/auth_service.dart';
import '../main_navigation_screen.dart';
import '../welcome/welcome_screen.dart';

class AppStartupGate extends StatefulWidget {
  const AppStartupGate({super.key});

  @override
  State<AppStartupGate> createState() => _AppStartupGateState();
}

class _AppStartupGateState extends State<AppStartupGate> {
  bool _isLoading = true;
  bool _isReadyForHome = false;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    final generated = await CurriculumGeneratorService.isRoadmapGenerated();
    final loggedIn = await AuthService.isLoggedIn();

    if (mounted) {
      setState(() {
        _isReadyForHome = generated && loggedIn;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CapyMascotWidget(state: MascotState.idle, size: 100),
        ),
      );
    }

    if (_isReadyForHome) {
      return const MainNavigationScreen();
    }

    return const WelcomeScreen();
  }
}
