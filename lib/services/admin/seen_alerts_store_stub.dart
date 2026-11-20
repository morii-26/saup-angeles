final Map<String, int> _memory = {};

int? readProfileEditsSeenAt(String uid) => _memory[uid];

void writeProfileEditsSeenAt(String uid, int epochMs) {
  _memory[uid] = epochMs;
}
