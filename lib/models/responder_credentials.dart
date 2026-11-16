//rklz yyfn nzkv qone (16 character password)
class ResponderCredentials {
  final String responderCode;
  final String email;
  final String temporaryPassword;

  /// Whether the server managed to email these details to the responder.
  /// The account exists either way; when false the dispatcher must hand the
  /// details over directly.
  final bool emailSent;

  const ResponderCredentials({
    required this.responderCode,
    required this.email,
    required this.temporaryPassword,
    this.emailSent = false,
  });
}