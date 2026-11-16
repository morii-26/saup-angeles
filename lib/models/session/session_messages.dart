// Shown on the sign-in page after the app signs someone out by itself.

/// Another browser signed in to the same account.
const kSessionRevokedMessage =
    'Your account was logged in from another device. '
    'You have been signed out.';

/// A signed-in browser that cannot prove which session it belongs to
/// (for example it was signed in before single-session enforcement existed,
/// or its stored session ID was cleared).
const kSessionMissingMessage =
    'Your session could not be verified. Please sign in again.';
