import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/providers/auth_providers.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../core/validators/form_validators.dart';
import 'shared_widget_barrel.dart';
import '../../features/postLogin/users/user_barrel.dart';

class UserProfilePage extends ConsumerStatefulWidget {
  const UserProfilePage({super.key});

  @override
  ConsumerState<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends ConsumerState<UserProfilePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _routeController = TextEditingController();
  bool _initialized = false;

  @override
  void dispose() {
    _nameController.dispose();
    _routeController.dispose();
    super.dispose();
  }

  Future<void> _updateProfile(ModelUser profile) async {
    if (_formKey.currentState!.validate()) {
      final updatedData = {
        ModelUserFields.fullName: _nameController.text,
        ModelUserFields.preferredRouteId: _routeController.text,
      };

      await Supabase.instance.client
          .from(ModelUserFields.table)
          .update(updatedData)
          .eq(ModelUserFields.userId, profile.userId);

      await ref.read(authServiceProvider).loadAndStoreUserProfile();
      SnackbarUtils.showSuccess('Profile updated!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(enrichedUserProfileProvider);
    final theme = Theme.of(context);

    return profileAsync.when(
      data: (profile) {
        if (profile == null) {
          return const Scaffold(body: Center(child: Text('No profile found')));
        }

        // Initialize controllers once
        if (!_initialized) {
          _nameController.text = profile.fullName ?? '';
          _routeController.text = profile.preferredRouteId ?? '';
          _initialized = true;
        }

        final fullName = profile.fullName?.trim() ?? '';
        final nameParts = fullName
            .split(RegExp(r'\s+'))
            .where((part) => part.isNotEmpty)
            .toList();
        final initials = nameParts.isEmpty
            ? '?'
            : nameParts.take(2).map((part) => part[0]).join();
        final authUser = Supabase.instance.client.auth.currentUser;
        final email = profile.email?.trim().isNotEmpty == true
            ? profile.email!.trim()
            : authUser?.email?.trim();
        final avatarUrl = profile.avatarUrl?.trim();
        final role =
            profile.resolvedLabels['role_id_label']?.toString() ??
            profile.roleId ??
            'Unknown Role';

        return Scaffold(
          appBar: CustomAppBar(title: 'Your Profile', showBack: false),
          drawer: const CustomDrawer(),
          body: SingleChildScrollView(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const SizedBox(height: 20),
                    // Avatar
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundImage: avatarUrl != null && avatarUrl.isNotEmpty
                          ? NetworkImage(avatarUrl)
                          : null,
                      onForegroundImageError:
                          avatarUrl != null && avatarUrl.isNotEmpty
                          ? (exception, stackTrace) {}
                          : null,
                      child: Text(
                        initials.toUpperCase(),
                        style: theme.textTheme.displayMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      fullName.isNotEmpty ? fullName : 'No Name',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    if (email != null && email.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        email,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'Role : $role',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    // Form Card
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Personal Information',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                              const SizedBox(height: 20),
                              TextFormField(
                                controller: _nameController,
                                decoration: InputDecoration(
                                  labelText: 'Full Name',
                                  prefixIcon: const Icon(Icons.person_outline),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: BorderSide(
                                      color: theme.colorScheme.outlineVariant,
                                    ),
                                  ),
                                ),
                                validator: FormValidators.required(
                                  message: 'Enter your name',
                                ),
                              ),
                              const SizedBox(height: 20),
                              RouteDropdown(
                                initialRouteId: profile.preferredRouteId,
                                onRouteSelected: (selectedRouteId) {
                                  if (selectedRouteId != null) {
                                    _routeController.text = selectedRouteId;
                                  }
                                },
                              ),
                              const SizedBox(height: 32),
                              SizedBox(
                                height: 50,
                                child: ElevatedButton(
                                  onPressed: () => _updateProfile(profile),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: theme.colorScheme.primary,
                                    foregroundColor:
                                        theme.colorScheme.onPrimary,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 2,
                                  ),
                                  child: const Text(
                                    'Update Profile',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ],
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
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
    );
  }
}
