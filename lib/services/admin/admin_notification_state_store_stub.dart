final Map<String, String> _memory = {};

String? readAdminNotificationState(String uid) => _memory[uid];

void writeAdminNotificationState(String uid, String json) {
  _memory[uid] = json;
}
