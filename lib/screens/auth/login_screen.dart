import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../main.dart';
import '../../services/auth_service.dart';
import '../../utils/ui_feedback.dart';
import 'register_screen.dart';
import '../legal/legal_viewer_screen.dart';

class LoginScreen extends StatefulWidget {
  final bool returnToCallerOnClientLogin;
  const LoginScreen({
    super.key,
    this.returnToCallerOnClientLogin = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _pwdCtrl = TextEditingController();
  final _authService = AuthService();

  bool _isLoading = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _pwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    // Vérification via FormState
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final email = _emailCtrl.text.trim();
    final pwd = _pwdCtrl.text.trim();

    setState(() => _isLoading = true);

    try {
      final user = await _authService.signInWithEmailAndPassword(
        email: email,
        password: pwd,
      );
      final role = user != null ? await _authService.getUserRole(user.uid) : null;
      if (!mounted) return;
      if (role == UserRole.livreur) {
        Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AuthGate()),
          (route) => false,
        );
      } else if (widget.returnToCallerOnClientLogin && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      } else {
        Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AuthGate()),
          (route) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        String errorMsg = "Erreur de connexion";
        final errorStr = e.toString().toLowerCase();

        // Analyse claire des codes d'erreur couramment renvoyés par Firebase Auth
        if (errorStr.contains('wrong-password') ||
            errorStr.contains('user-not-found') ||
            errorStr.contains('invalid-credential')) {
          errorMsg =
              "Identifiants incorrects. Veuillez vérifier votre adresse email et votre mot de passe.";
        } else if (errorStr.contains('invalid-email')) {
          errorMsg = "L'adresse email saisie n'est pas dans un format valide.";
        } else if (errorStr.contains('user-disabled')) {
          errorMsg =
              "Ce compte a été suspendu ou désactivé par un administrateur.";
        } else if (errorStr.contains('too-many-requests')) {
          errorMsg =
              "Trop de tentatives de connexion échouées. Essayez à nouveau plus tard.";
        } else {
          errorMsg = e.toString();
        }

        UiFeedback.showError(context, errorMsg);
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _forgotPassword() async {
    final resetEmailCtrl = TextEditingController(text: _emailCtrl.text.trim());
    String? dialogError;
    bool isSending = false;

    final sentEmail = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submit() async {
            final email = resetEmailCtrl.text.trim();
            final regex = RegExp(
              r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9-]+\.[a-zA-Z]+",
            );
            if (email.isEmpty || !regex.hasMatch(email)) {
              setDialogState(() {
                dialogError = "Veuillez saisir une adresse e-mail valide.";
              });
              return;
            }

            setDialogState(() {
              isSending = true;
              dialogError = null;
            });

            try {
              await _authService.sendPasswordResetEmail(email);
              if (ctx.mounted) {
                Navigator.of(ctx).pop(email);
              }
            } catch (e) {
              if (ctx.mounted) {
                setDialogState(() {
                  isSending = false;
                  dialogError = e.toString().replaceFirst('Exception: ', '');
                });
              }
            }
          }

          return AlertDialog(
            backgroundColor: AppTheme.surface,
            title: const Row(
              children: [
                Icon(Icons.lock_reset, color: AppTheme.greenXl),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "Mot de passe oublié",
                    style: TextStyle(color: AppTheme.cream, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Saisissez votre adresse e-mail pour recevoir un lien de réinitialisation de mot de passe.",
                  style: TextStyle(color: AppTheme.muted2, fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: resetEmailCtrl,
                  enabled: !isSending,
                  keyboardType: TextInputType.emailAddress,
                  autofocus: resetEmailCtrl.text.trim().isEmpty,
                  onSubmitted: (_) => isSending ? null : submit(),
                  style: const TextStyle(color: AppTheme.cream),
                  decoration: _buildInputDecoration(
                    hint: "exemple@gmail.com",
                    icon: Icons.email_outlined,
                  ),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    dialogError!,
                    style: const TextStyle(color: AppTheme.redL, fontSize: 12.5),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: isSending ? null : () => Navigator.of(ctx).pop(),
                child: const Text("Annuler", style: TextStyle(color: AppTheme.muted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green),
                onPressed: isSending ? null : submit,
                child: isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Text("Envoyer le lien", style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );

    resetEmailCtrl.dispose();

    if (sentEmail != null && sentEmail.isNotEmpty && mounted) {
      if (_emailCtrl.text.trim().isEmpty) {
        _emailCtrl.text = sentEmail;
      }
      UiFeedback.showSuccess(
        context,
        "E-mail de réinitialisation envoyé ! Vérifiez votre boîte de réception et vos spams.",
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 40.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (Navigator.of(context).canPop())
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back, color: AppTheme.cream),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                const SizedBox(height: 24),

                // Logo officiel
                Center(
                  child: Image.asset(
                    'assets/logo_long.png',
                    height: 54,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                    errorBuilder: (context, error, stackTrace) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface3,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text("OpenFood",
                          style: TextStyle(
                              color: AppTheme.cream,
                              fontWeight: FontWeight.bold,
                              fontSize: 20)),
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                const Text(
                  "Te revoilà !",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: 'Bricolage Grotesque',
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.cream),
                ),
                const SizedBox(height: 8),
                const Text(
                  "Connecte-toi pour continuer.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted, fontSize: 14),
                ),

                const SizedBox(height: 48),

                // Email
                _buildInputLabel("Adresse Email"),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: AppTheme.cream),
                  decoration: _buildInputDecoration(
                      hint: "exemple@gmail.com", icon: Icons.email_outlined),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return "L'email est requis";
                    }
                    final regex = RegExp(
                        r"^[a-zA-Z0-9.a-zA-Z0-9.!#$%&'*+-/=?^_`{|}~]+@[a-zA-Z0-9-]+\.[a-zA-Z]+");
                    if (!regex.hasMatch(value)) {
                      return "L'email n'est pas valide";
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 20),

                // Mot de passe
                _buildInputLabel("Mot de passe"),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _pwdCtrl,
                  obscureText: _obscurePassword,
                  style: const TextStyle(color: AppTheme.cream),
                  decoration: _buildInputDecoration(
                    hint: "Ton mot de passe",
                    icon: Icons.lock_outline,
                    suffixIcon: IconButton(
                      icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                          color: AppTheme.muted,
                          size: 20),
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return "Le mot de passe est requis";
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    onTap: _forgotPassword,
                    child: const Text("Mot de passe oublié ?",
                        style: TextStyle(
                            color: AppTheme.greenXl,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                  ),
                ),

                const SizedBox(height: 48),

                // Bouton
                GestureDetector(
                  onTap: _isLoading ? null : _signIn,
                  child: Container(
                    height: 56,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppTheme.green, Color(0xFF145C26)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.green.withValues(alpha: 0.3),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: _isLoading
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 3))
                          : const Text(
                              "Se connecter",
                              style: TextStyle(
                                  fontFamily: 'Bricolage Grotesque',
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700),
                            ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // Créer un compte
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text("Nouveau ici ? ",
                        style: TextStyle(color: AppTheme.muted)),
                    GestureDetector(
                      onTap: () async {
                        final created = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RegisterScreen(
                              returnToCallerOnClientLogin: widget.returnToCallerOnClientLogin,
                            ),
                          ),
                        );
                        if (created == true && mounted && Navigator.of(context).canPop()) {
                          Navigator.of(context).pop(true);
                        }
                      },
                      child: const Text("Créer un compte",
                          style: TextStyle(
                              color: AppTheme.greenXl,
                              fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),

                const SizedBox(height: 28),

                // Mention légale N2D
                Center(
                  child: GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LegalViewerScreen()),
                    ),
                    child: const Text(
                      "En continuant, vous acceptez les Conditions Générales (CGU / CGV) & la Politique de Remboursement de N2D NEW DELIVERY DRIVER.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 11,
                        height: 1.4,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInputLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppTheme.muted2,
      ),
    );
  }

  InputDecoration _buildInputDecoration(
      {required String hint, required IconData icon, Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppTheme.muted),
      prefixIcon: Icon(icon, color: AppTheme.muted, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppTheme.surface,
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
      errorStyle: const TextStyle(color: Color(0xFFFF5252), fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3),
      errorMaxLines: 3,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: AppTheme.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.green, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.redL, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppTheme.redL, width: 2),
      ),
    );
  }
}
