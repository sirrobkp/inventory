/// Subscription / licensing backend (your Firebase project).
///
/// Leave the placeholders as they are and the app runs with NO licence checks (useful for your own use or testing).
/// To enable subscriptions, put your Firebase project ID and Web API key here (or pass
/// --dart-define=LICENSE_PROJECT=... --dart-define=LICENSE_API_KEY=... when building), then use the Kibo Admin app
/// to manage subscribers. Anonymous sign-in must be enabled in Firebase Authentication.
const licenseProject = String.fromEnvironment('LICENSE_PROJECT', defaultValue: 'polis-ce2cb');
const licenseApiKey = String.fromEnvironment('LICENSE_API_KEY', defaultValue: 'AIzaSyC_JwsEnMazj4OKg5zz_u4SuPx5dqoAtj0');
const appVersion = '1.0.0';
