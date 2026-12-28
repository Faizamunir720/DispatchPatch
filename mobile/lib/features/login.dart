part of '../main.dart';

class Login extends ConsumerStatefulWidget {
  final Ui ui;
  const Login(this.ui, {super.key});
  @override
  ConsumerState<Login> createState() => _Login();
}

class _Login extends ConsumerState<Login> {
  final user = TextEditingController(), pass = TextEditingController();
  late final server = TextEditingController(
    text: ref.read(session.notifier).server,
  );
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    user.dispose();
    pass.dispose();
    server.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navy,
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
        children: [
          const Align(
            alignment: Alignment.centerLeft,
            child: Icon(
              Icons.route_rounded,
              size: 60,
              color: Color(0xff55e0ca),
            ),
          ),
          const Text(
            'DispatchPatch',
            style: TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
          const Text(
            'RAWALPINDI    /    BRANCH 01',
            style: TextStyle(color: Color(0xff8ccecb), letterSpacing: 2),
          ),
          const SizedBox(height: 40),
          Form(
            key: form,
            child: panel([
              title('Sign in to your shift'),
              for (final c in [user, pass])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextFormField(
                    controller: c,
                    obscureText: c == pass,
                    validator: (v) => v!.trim().isEmpty ? 'Required' : null,
                    decoration: InputDecoration(
                      labelText: c == user ? 'Account ID' : 'Password',
                    ),
                  ),
                ),
              if (!server.text.startsWith('https://'))
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text(
                    'Connection settings',
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                  initiallyExpanded: widget.ui.offline,
                  maintainState: true,
                  children: [
                    TextFormField(
                      controller: server,
                      enabled: !widget.ui.busy,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      validator: ref.read(session.notifier).validateServer,
                      decoration: const InputDecoration(
                        labelText: 'Server address',
                        helperText: 'Use your Mac’s Wi-Fi IP on a phone',
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              if (widget.ui.error.isNotEmpty) tag(widget.ui.error, red),
              if (widget.ui.busy)
                const LinearProgressIndicator()
              else
                button('Sign in', () {
                  if (form.currentState!.validate()) {
                    ref.read(session.notifier).setServer(server.text);
                    context.go('/');
                    ref
                        .read(session.notifier)
                        .login(user.text.trim(), pass.text);
                  }
                }),
            ]),
          ),
          const Text('DEMO ACCOUNTS', style: TextStyle(color: Colors.white70)),
          Wrap(
            spacing: 6,
            children: [
              for (final a in ['SUP', 'R01', 'R02', 'R03', 'R04', 'C01', 'C08'])
                ActionChip(
                  label: Text('U-$a'),
                  onPressed: () {
                    user.text = 'U-$a';
                    if (!server.text.startsWith('https://')) {
                      pass.text = 'Welcome123!';
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
