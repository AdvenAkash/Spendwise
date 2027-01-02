import 'dart:convert';
import 'dart:typed_data';

class Split {
  Split(this.amount, this.people, this.paid) {
    final names = people.map((p) => p.trim().toLowerCase()).toSet();
    if (people.isEmpty ||
        people.length > 19 ||
        names.length != people.length ||
        names.contains('you') ||
        people.any((s) => s.trim().isEmpty || s.length > 40) ||
        amount < people.length + 1 ||
        !people.toSet().containsAll(paid)) {
      throw const FormatException(
        'Enter 1–19 unique names. Allow at least one minor unit per person including you.',
      );
    }
  }
  final int amount;
  final List<String> people;
  final Set<String> paid;
  int share(int i) {
    final n = people.length + 1;
    return amount ~/ n + (i < amount % n ? 1 : 0);
  }

  int get pending {
    var n = 0;
    for (final (i, name) in people.indexed) {
      if (!paid.contains(name)) {
        n += share(i + 1);
      }
    }
    return n;
  }

  factory Split.read(Map<String, dynamic> m) => Split(
    m['amount'],
    List<String>.from(m['people']),
    Set<String>.from(m['paid']),
  );
  Map<String, dynamic> toJson() => {
    'amount': amount,
    'people': people,
    'paid': paid.toList(),
  };
}

class Receipt {
  Receipt(this.bytes) {
    if (bytes.length > maxSize) {
      throw const FormatException('Use a receipt up to 2 MiB.');
    }
    if (bytes.length < 8) {
      throw const FormatException('Invalid receipt.');
    }
    if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) {
      extension = 'jpg';
    } else if (base64Encode(bytes.sublist(0, 8)) == 'iVBORw0KGgo=') {
      extension = 'png';
    } else if (String.fromCharCodes(bytes.take(5)) == '%PDF-') {
      extension = 'pdf';
    } else {
      throw const FormatException('Choose a JPEG, PNG or PDF.');
    }
  }
  static const maxSize = 2 * 1024 * 1024;
  final Uint8List bytes;
  late final String extension;
  factory Receipt.read(Map<String, dynamic> m) =>
      Receipt(base64Decode(m['bytes']));
  Map<String, dynamic> toJson() => {'bytes': base64Encode(bytes)};
}
