import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:ping/models/user_model.dart';
import 'package:ping/widgets/common/app_dialog.dart';

import '../../core/utils/logger.dart';
import '../../core/theme/app_theme.dart';
import '../../core/router/app_router.dart';
import '../../core/extensions/context_extensions.dart';
import '../../viewmodels/auth_viewmodel.dart';
import '../../viewmodels/profile_viewmodel.dart';
import '../../viewmodels/presence_viewmodel.dart';
import '../../widgets/common/app_loading_indicator.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _usernameController;
  late TextEditingController _ageController;
  String? _selectedGender;
  String _appVersion = '1.0.0';

  @override
  void initState() {
    super.initState();
    final user = ref.read(authViewModelProvider).currentUser;
    _nameController = TextEditingController(text: user?.displayName ?? '');
    _usernameController = TextEditingController(text: user?.username ?? '');
    _ageController = TextEditingController(text: user?.age?.toString() ?? '');
    _selectedGender = user?.gender;

    _nameController.addListener(_rebuild);
    _usernameController.addListener(_onUsernameChanged);
    _ageController.addListener(_rebuild);
    _loadAppVersion();
  }

  void _rebuild() => setState(() {});

  void _onUsernameChanged() {
    _rebuild();
    final username = _usernameController.text.trim();
    if (username.isNotEmpty) {
      ref.read(profileViewModelProvider.notifier).checkUsername(username);
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = '${packageInfo.version}+${packageInfo.buildNumber}';
        });
      }
    } catch (e) {
      Log.e('ProfileScreen', 'Failed to load app version', e);
      // Fallback to default version if plugin fails (e.g. during hot reload)
    }
  }

  bool get _hasChanges {
    final user = ref.read(authViewModelProvider).currentUser;
    if (user == null) return false;

    final nameChanged = _nameController.text.trim() != (user.displayName ?? '');
    final usernameChanged = _usernameController.text.trim() != user.username;
    final ageChanged =
        _ageController.text.trim() != (user.age?.toString() ?? '');
    final genderChanged = _selectedGender != user.gender;

    return nameChanged || usernameChanged || ageChanged || genderChanged;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;

    final state = ref.read(profileViewModelProvider);
    if (state.isUsernameAvailable == false) {
      context.showSnack('Username is already taken.', isError: true);
      return;
    }

    await ref
        .read(profileViewModelProvider.notifier)
        .updateProfile(
          displayName: _nameController.text.trim(),
          username: _usernameController.text.trim(),
          age: int.tryParse(_ageController.text.trim()) ?? 0,
          gender: _selectedGender ?? '',
        );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authViewModelProvider).currentUser;
    final profileState = ref.watch(profileViewModelProvider);

    ref.listen(profileViewModelProvider, (prev, next) {
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }
      if (next.successMessage != null &&
          next.successMessage != prev?.successMessage) {
        context.showSnack(next.successMessage!);
      }
    });

    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final confirmed = await AppDialog.show(
          context,
          title: 'Unsaved Changes',
          content:
              'You have unsaved changes. Are you sure you want to leave without saving?',
          confirmText: 'Leave',
          cancelText: 'Stay',
          isDestructive: true,
        );

        if (confirmed == true && context.mounted) {
          context.pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.surfaceDark,
        appBar: AppBar(
          title: const Text('Profile'),
          actions: [
            IconButton(
              icon: const Icon(
                Icons.logout_rounded,
                color: AppTheme.destructive,
              ),
              onPressed: () => _handleLogout(context),
              tooltip: 'Logout',
            ),
          ],
        ),
        body: profileState.isLoading
            ? const AppLoadingIndicator(message: 'Saving profile...')
            : LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(AppTheme.spacingL),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight:
                            constraints.maxHeight - (AppTheme.spacingL * 2),
                      ),
                      child: IntrinsicHeight(
                        child: Form(
                          key: _formKey,
                          child: Column(
                            children: [
                              // Avatar
                              _buildAvatarSection(user).animate().fadeIn(duration: 400.ms).scale(begin: const Offset(0.9, 0.9)),
                              const SizedBox(height: AppTheme.spacingXl),

                              // Name
                              _buildTextField(
                                controller: _nameController,
                                label: 'Full Name',
                                hint: 'Enter your name',
                                icon: Icons.person_outline_rounded,
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty)
                                    return 'Name is required';
                                  if (value.trim().length < 2)
                                    return 'Name too short';
                                  return null;
                                },
                              ).animate().fadeIn(delay: 100.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),
                              const SizedBox(height: AppTheme.spacingM),

                              // Username
                              _buildUsernameField(profileState).animate().fadeIn(delay: 200.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),
                              const SizedBox(height: AppTheme.spacingM),

                              // Age & Gender Row
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: _buildTextField(
                                      controller: _ageController,
                                      label: 'Age',
                                      hint: 'Your age',
                                      icon: Icons.calendar_today_rounded,
                                      keyboardType: TextInputType.number,
                                      validator: (value) {
                                        if (value == null || value.isEmpty)
                                          return 'Required';
                                        final age = int.tryParse(value);
                                        if (age == null)
                                          return 'Invalid number';
                                        if (age < 18) return 'Must be 18+';
                                        if (age > 99) return 'Max age is 99';
                                        return null;
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: AppTheme.spacingM),
                                  Expanded(child: _buildGenderDropdown()),
                                ],
                              ).animate().fadeIn(delay: 300.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),
                              const SizedBox(height: AppTheme.spacingXl),

                              // Save Button
                              SizedBox(
                                width: double.infinity,
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 200),
                                  opacity: _hasChanges ? 1.0 : 0.5,
                                  child: ElevatedButton(
                                    onPressed:
                                        (profileState.isCheckingUsername ||
                                            !_hasChanges)
                                        ? null
                                        : _saveProfile,
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      backgroundColor: AppTheme.accentViolet,
                                    ),
                                    child: const Text('Save Profile'),
                                  ),
                                ),
                              ).animate().fadeIn(delay: 400.ms, duration: 400.ms).slideY(begin: 0.1, end: 0),

                              const Spacer(),
                              const SizedBox(height: AppTheme.spacingXl),

                              // App Version
                              Center(
                                child: Text(
                                  'Version $_appVersion',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: AppTheme.textMuted),
                                ),
                              ),
                              const SizedBox(height: AppTheme.spacingS),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildAvatarSection(UserModel? user) {
    return Center(
      child: Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppTheme.accentViolet, width: 2),
        ),
        child: ClipOval(child: _buildDefaultAvatar(user)),
      ),
    );
  }

  Widget _buildDefaultAvatar(UserModel? user) {
    return Container(
      color: AppTheme.surfaceCard,
      child: Center(
        child: Text(
          user?.label[0].toUpperCase() ?? '?',
          style: const TextStyle(
            fontSize: 48,
            fontWeight: FontWeight.bold,
            color: AppTheme.accentViolet,
          ),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: Icon(icon, color: AppTheme.textSecondary, size: 20),
          ),
          validator:
              validator ??
              (value) {
                if (value == null || value.trim().isEmpty) return 'Required';
                return null;
              },
        ),
      ],
    );
  }

  Widget _buildUsernameField(ProfileState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Username', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        TextFormField(
          controller: _usernameController,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'Choose a unique username',
            prefixIcon: const Icon(
              Icons.alternate_email_rounded,
              color: AppTheme.textSecondary,
              size: 20,
            ),
            suffixIcon: state.isCheckingUsername
                ? const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : state.isUsernameAvailable == true
                ? const Icon(
                    Icons.check_circle_outline_rounded,
                    color: AppTheme.online,
                  )
                : state.isUsernameAvailable == false
                ? const Icon(
                    Icons.error_outline_rounded,
                    color: AppTheme.destructive,
                  )
                : null,
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty)
              return 'Username is required';
            if (value.contains(' ')) return 'Spaces are not allowed';
            if (value.length < 3) return 'Too short (min 3)';
            if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(value)) {
              return 'Only letters, numbers, and underscores';
            }
            if (state.isUsernameAvailable == false) return 'Already taken';
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildGenderDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Gender', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _selectedGender,
          dropdownColor: AppTheme.surfaceElevated,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            prefixIcon: Icon(
              Icons.wc_rounded,
              color: AppTheme.textSecondary,
              size: 20,
            ),
          ),
          items: [
            'Male',
            'Female',
            'Prefer not to say',
          ].map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
          onChanged: (value) => setState(() => _selectedGender = value),
          isExpanded: true,
          validator: (value) => value == null ? 'Required' : null,
        ),
      ],
    );
  }

  Future<void> _handleLogout(BuildContext context) async {
    final confirm = await AppDialog.show(
      context,
      title: 'Logout?',
      content:
          'Are you sure you want to sign out? Your presence and active sessions will be cleared.',
      confirmText: 'Logout',
      isDestructive: true,
    );

    if (confirm == true && mounted) {
      // Stop presence first
      ref.read(presenceServiceProvider).stop();
      await ref.read(authViewModelProvider.notifier).signOut();
      if (mounted) context.go(AppRoutes.login);
    }
  }
}
