import 'accounts_responses.dart';

/// A controlled build must have explicit Backend Engineering acceptance for
/// each operation in addition to the corresponding server capability.
enum AccountLifecycle {
  registration,
  passwordRecovery,
  profile,
  passwordChange;

  bool available(Set<AccountLifecycle> accepted, BootstrapResponse? bootstrap) {
    if (!accepted.contains(this) || bootstrap == null) return false;
    final features = bootstrap.features;
    return switch (this) {
      registration =>
        features[AccountsFeature.registration] == true &&
            features[AccountsFeature.nativeRegistration] == true,
      passwordRecovery => features[AccountsFeature.passwordRecovery] == true,
      profile => features[AccountsFeature.profile] == true,
      passwordChange => bootstrap.additionalFeatures['password_change'] == true,
    };
  }
}
