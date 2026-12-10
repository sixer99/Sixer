import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Routes signed-out visitors to the public dashboard and signed-in users
/// according to the role assigned in public.user_roles.
///
/// Signup does not assign a role. A super admin must assign the role through
/// the trusted Supabase SQL Editor/admin workflow.
class SixerAuthGate extends StatelessWidget {
  final Widget publicHome;
  final Widget managementHome;

  const SixerAuthGate({
    super.key,
    required this.publicHome,
    required this.managementHome,
  });

  @override
  Widget build(BuildContext context) {
    final supabase = Supabase.instance.client;

    return StreamBuilder<AuthState>(
      stream: supabase.auth.onAuthStateChange,
      builder: (context, authSnapshot) {
        final session = supabase.auth.currentSession;

        if (session == null) {
          return publicHome;
        }

        return FutureBuilder<Map<String, dynamic>?>(
          key: ValueKey(session.user.id),
          future: supabase
              .from('user_roles')
              .select('role')
              .eq('user_id', session.user.id)
              .maybeSingle(),
          builder: (context, roleSnapshot) {
            if (roleSnapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }

            if (roleSnapshot.hasError) {
              return _AccessStatusPage(
                title: 'Unable to verify access',
                message:
                    'Sixer could not check your account role. Please try again later or contact the administrator.',
                publicHome: publicHome,
                showRetry: true,
              );
            }

            final role = roleSnapshot.data?['role'] as String?;

            if (role == 'super_admin' ||
                role == 'tournament_organizer' ||
                role == 'scorer') {
              return managementHome;
            }

            return _AccessStatusPage(
              title: 'Account awaiting access',
              message:
                  'Your account is signed in, but an Organizer or Scorer role has not been assigned yet. Please contact the Sixer administrator. You can still browse cricket data as a guest.',
              publicHome: publicHome,
            );
          },
        );
      },
    );
  }
}

class _AccessStatusPage extends StatelessWidget {
  final String title;
  final String message;
  final Widget publicHome;
  final bool showRetry;

  const _AccessStatusPage({
    required this.title,
    required this.message,
    required this.publicHome,
    this.showRetry = false,
  });

  Future<void> _signOut(BuildContext context) async {
    await Supabase.instance.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SIXER Account'),
        backgroundColor: const Color(0xFF087F5B),
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  showRetry ? Icons.error_outline : Icons.hourglass_top,
                  size: 64,
                  color: showRetry ? Colors.orange : const Color(0xFF087F5B),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => publicHome),
                      );
                    },
                    child: const Text('Browse as Guest'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => _signOut(context),
                    child: const Text('Sign Out'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
