final Map<String, String> _memory = {};

String? readStoredSessionId(String uid) => _memory[uid];

void writeStoredSessionId(String uid, String sessionId) {
  _memory[uid] = sessionId;
}

void clearStoredSessionId(String uid) {
  _memory.remove(uid);
}
