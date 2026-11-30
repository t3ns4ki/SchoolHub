abstract final class AppInfo {
  static const version = '0.5 Beta';
  static const build = '0.5.0-beta.1+13';
  // A public build intentionally has no personal support address embedded.
  static const supportEmail = String.fromEnvironment('SCHOOLHUB_SUPPORT_EMAIL');
}
