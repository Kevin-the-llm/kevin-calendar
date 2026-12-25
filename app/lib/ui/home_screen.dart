import 'package:material_ui/material_ui.dart';

/// A placeholder first screen. Replace it with the app's own.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(child: Text('Nothing here yet.')),
    );
  }
}
