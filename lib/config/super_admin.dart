class SuperAdminConfig {
  // Add every account email that must always have super admin rights.
  static const Set<String> bootstrapEmails = {
    'carelledjeuwou@gmail.com',
    'admin@gmail.com',
  };

  // Optional shortcuts for admin login with username in the "prenom" field.
  // Example: typing "admin" will authenticate against admin@gmail.com.
  static const Map<String, String> bootstrapUsernameToEmail = {
    'admin': 'admin@gmail.com',
  };

  // Any of these usernames will be promoted to super_admin at login/register.
  // Keep this list very short in production.
  static const Set<String> bootstrapUsernames = {
    'admin',
  };

  static bool isBootstrapEmail(String? email) {
    if (email == null) return false;
    return bootstrapEmails.contains(email.trim().toLowerCase());
  }

  static String? emailForUsername(String? username) {
    if (username == null) return null;
    return bootstrapUsernameToEmail[username.trim().toLowerCase()];
  }

  static bool isBootstrapUsername(String? username) {
    if (username == null) return false;
    return bootstrapUsernames.contains(username.trim().toLowerCase());
  }
}
