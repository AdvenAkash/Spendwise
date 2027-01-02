import 'dart:convert';
import 'package:uuid/uuid.dart';

class Profiles {
  const Profiles([this.active = '', this.names = const {'': 'Personal'}]);
  final String active;
  final Map<String, String> names;
  String encode() => jsonEncode({'active': active, 'names': names});
  factory Profiles.decode(String value) {
    final map = jsonDecode(value);
    final names = Map<String, String>.from(map['names']);
    if (!names.containsKey('') ||
        !names.containsKey(map['active']) ||
        names.keys.any(
          (id) => id.isNotEmpty && !RegExp(r'^[a-f0-9-]{36}$').hasMatch(id),
        )) {
      throw const FormatException('Invalid local profile index.');
    }
    return Profiles(map['active'], names);
  }
  Profiles named(String raw, {String? id}) {
    final name = raw.trim();
    if (name.isEmpty ||
        name.length > 32 ||
        names.entries.any(
          (e) => e.key != id && e.value.toLowerCase() == name.toLowerCase(),
        )) {
      throw const FormatException(
        'Use a unique profile name of up to 32 characters.',
      );
    }
    return Profiles(active, {...names, id ?? const Uuid().v4(): name});
  }

  Profiles select(String id) {
    if (!names.containsKey(id)) {
      throw const FormatException('Unknown profile.');
    }
    return Profiles(id, names);
  }
}
